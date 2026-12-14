# Question 4 | GenAI Clinical Data Assistant
# Last Updated: 14/12/2026
# Author: Natalie Marryatt
# Run from the repository root with the project's Python environment.
# python question_4_python/01_gen_ai.py --model gpt-4.1-mini "[question]"


## Set Up Libraries ======
import argparse
import json
import os
import re
from pathlib import Path
from typing import Annotated

import pandas as pd
from langchain_core.output_parsers import StrOutputParser
from langchain_core.prompts import ChatPromptTemplate
from langchain_core.runnables import Runnable
from langchain_openai import ChatOpenAI
from pydantic import BaseModel, ConfigDict, StringConstraints, ValidationError, field_validator


## Define the AE Schema ======
# Maps each AE variable to its clinical description and filtering strategy.
# For categorical variables, unique values from the dataset are included
# in the prompt to guide the LLM's selection.
AE_SCHEMA = {
    # Identifiers
    "STUDYID": ("Study identifier.", "exact"),
    "DOMAIN": ("SDTM domain abbreviation.", "exact"),
    "USUBJID": ("Unique participant identifier.", "exact"),
    "AESEQ": ("Adverse event sequence number within a participant.", "exact"),
    "AESPID": ("Sponsor-defined adverse event identifier.", "exact"),

    # Reported and coded adverse event terms
    "AETERM": ("Reported adverse event term, as recorded. "
               "Use for general symptom or condition queries.", "contains"),
    "AELLT": ("Dictionary lowest-level term.", "contains"),
    "AELLTCD": ("Dictionary lowest-level term code.", "exact"),
    "AEDECOD": ("Dictionary-derived preferred term. "
                "Use for explicitly coded or standardised event queries.", "contains"),
    "AEPTCD": ("Dictionary preferred term code.", "exact"),
    "AEHLT": ("Dictionary high-level term.", "contains"),
    "AEHLTCD": ("Dictionary high-level term code.", "exact"),
    "AEHLGT": ("Dictionary high-level group term.", "contains"),
    "AEHLGTCD": ("Dictionary high-level group term code.", "exact"),

    # Body system classification
    "AEBODSYS": ("Body system or organ class assigned for analysis.", "contains"),
    "AEBDSYCD": ("Analysis body system or organ class code.", "exact"),
    "AESOC": ("Primary system organ class. "
              "Use for general body system or organ class queries.", "contains"),
    "AESOCCD": ("Primary system organ class code.", "exact"),

    # Event characteristics and treatment relationship
    "AESEV": ("Reported severity or intensity of the event.", "category"),
    "AESER": ("Whether the event met seriousness criteria.", "category"),
    "AEACN": ("Action taken with study treatment in response to the event.", "category"),
    "AEREL": ("Assessed causal relationship to study treatment.", "category"),
    "AEOUT": ("Clinical outcome or recovery status of the event.", "category"),

    # Seriousness criteria and additional event indicators
    "AESCAN": ("Whether the event involved cancer.", "category"),
    "AESCONG": ("Whether the event involved a congenital anomaly or birth defect.", "category"),
    "AESDISAB": ("Whether the event caused significant or persistent disability.", "category"),
    "AESDTH": ("Whether the event resulted in death.", "category"),
    "AESHOSP": ("Whether the event required or prolonged hospitalisation.", "category"),
    "AESLIFE": ("Whether the event was life-threatening.", "category"),
    "AESOD": ("Whether the event occurred with an overdose.", "category"),

    # Event timing
    "AEDTC": ("Date or datetime of adverse event data collection.", "date"),
    "AESTDTC": ("Date or datetime of event onset.", "date"),
    "AEENDTC": ("Date or datetime of event resolution or end.", "date"),
    "AESTDY": ("Study day of event onset.", "exact"),
    "AEENDY": ("Study day of event end.", "exact"),
}

class AEQuery(BaseModel):
    """A single filter supported by the adverse-event dataset."""

    model_config = ConfigDict(extra="forbid")

    target_column: str
    filter_value: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1)]

    # restrict queries to recognised AE variables
    @field_validator("target_column")
    @classmethod
    def validate_target_column(cls, value: str) -> str:
        if value not in AE_SCHEMA:
            raise ValueError("Choose a column from the AE schema.")
        return value


# Instructs LLM to translate natural language into a structured, single-column filter
QUERY_PROMPT = ChatPromptTemplate.from_messages(
    [
        (
            "system",
            "Translate the user's question into a single adverse event filter. "
            "Use the following dataset schema:\n{schema}\n"
            "Return a JSON object with exactly two keys: target_column and filter_value. "
            "Select a column from the schema and provide the filter value as a literal string. "
            "Use the observed category values as guidance for the dataset's terminology. "
            "A valid category can be absent from the data and return zero matches. "
            "For yes/no flags, use Y or N according to the question. "
            "For text searches, extract the relevant clinical term in its simplest form. "
            "For dates, use YYYY-MM-DD or the exact recorded datetime. "
            "The application returns unique participant counts and identifiers. "
            "Identify every condition stated in the question before choosing a filter. "
            "The filter must preserve all of those conditions. "
            "For example, moderate gastrointestinal adverse events requires both "
            "AESEV and AESOC, even though there is no conjunction in the question. "
            "If the request needs multiple conditions, a different result type, "
            "or a filter outside the schema, return "
            '{{"error": "unsupported question"}}.',
        ),
        ("human", "{question}"),
    ]
)


class ClinicalTrialDataAgent:
    """Use a language model to choose the filter, then query the data locally."""

    def __init__(self, events: pd.DataFrame, model: Runnable) -> None:
        """Initialise the agent using the supplied dataset and language model."""

        # Ensure participant identifiers are available
        if "USUBJID" not in events:
            raise ValueError("The AE dataset needs USUBJID to identify participants.")

        self.events = events

        # build dataset specific schema from available columns and observed categories
        schema = {}
        for column, (description, match_mode) in AE_SCHEMA.items():
            if column in events:
                field = {"description": description, "match": match_mode}
                if match_mode == "category":
                    field["values"] = sorted(events[column].dropna().astype("string").unique())
                schema[column] = field

        # construct a reusable prompt, model and parsing pipeline
        self.query_chain = (
            QUERY_PROMPT.partial(schema=json.dumps(schema))
            | model
            | StrOutputParser()
        )

    def parse_question(self, question: str) -> AEQuery:
        """Translate a natural language question into a validated AE query."""

        # Reject explicit severity and organ class combinations even if the model
        # would return a valid-looking filter that dropped one of the conditions.
        if self._mentions_severity_and_organ_class(question):
            raise ValueError(
                "This question cannot be answered using a single adverse event filter."
            )

        response = self.query_chain.invoke({"question": question})
        result = json.loads(response)

        if result == {"error": "unsupported question"}:
            raise ValueError(
                "This question cannot be answered using a single adverse event filter."
            )

        return AEQuery.model_validate(result)

    def _mentions_severity_and_organ_class(self, question: str) -> bool:
        """Recognise explicit combinations using the loaded AE terminology."""
        if not {"AESEV", "AESOC"}.issubset(self.events.columns):
            return False

        question = question.casefold()
        severities = self.events["AESEV"].dropna().str.strip().str.casefold().unique()
        organ_classes = self.events["AESOC"].dropna().str.strip().str.casefold().unique()
        # Accept class names with or without the trailing word "disorders".
        organ_terms = (name.removesuffix(" disorders") for name in organ_classes)

        return any(
            term and re.search(rf"\b{re.escape(term)}\b", question) for term in severities
        ) and any(
            term and re.search(rf"\b{re.escape(term)}\b", question) for term in organ_terms
        )

    def execute_query(self, query: AEQuery) -> dict[str, int | list[str]]:
        """Apply the validated filter and return unique participant IDs and count"""

        column = query.target_column
        if column not in self.events:
            raise ValueError(f"{column} is unavailable in the loaded AE dataset.")

        # standardise values for case-insensitive matching
        values = self.events[column].astype("string").str.strip().str.casefold()
        value = query.filter_value.casefold()

        # apply matching strategy defined in AE schema
        match_mode = AE_SCHEMA[column][1]

        if match_mode == "contains":
            matches = values.str.contains(value, regex=False, na=False)
        elif match_mode == "date":
            # match both date only and datetime records
            matches = values.eq(value) | values.str.startswith(f"{value}t", na=False)
        else:
            matches = values.eq(value)

        subject_ids = sorted(
            self.events.loc[matches.fillna(False), "USUBJID"]
            .dropna()
            .unique()
            .tolist()
        )

        return {"count": len(subject_ids), "subject_ids": subject_ids}

    def ask(self, question: str) -> dict[str, int | list[str]]:
        """Parse and execute a natural language question"""
        return self.execute_query(self.parse_question(question))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("question", help="A question about participants matching a single AE field.")
    parser.add_argument("--data", type=Path, default=Path(__file__).with_name("adae.csv"))
    parser.add_argument("--model", default=os.environ.get("OPENAI_MODEL"), help="OpenAI model ID.")
    args = parser.parse_args()

    if not args.data.is_file():
        parser.error(f"Input CSV not found at {args.data}. See the Question 4 setup in README.md.")
    if not os.environ.get("OPENAI_API_KEY"):
        parser.error(
            "Set OPENAI_API_KEY to run live queries, or run "
            "question_4_python/tests/test_gen_ai.py for offline examples."
        )
    if not args.model:
        parser.error("Choose an OpenAI model with --model or the OPENAI_MODEL environment variable.")

    try:
        events = pd.read_csv(args.data, dtype="string")
        model = ChatOpenAI(model=args.model).bind(
            response_format={"type": "json_object"}
        )
        agent = ClinicalTrialDataAgent(events, model)
        result = agent.ask(args.question)

    except ValidationError:
        parser.error("The model returned an invalid query.")
    except ValueError as error:
        parser.error(str(error))

    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
