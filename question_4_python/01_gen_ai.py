"""Translate an adverse-event question into a validated pandas filter."""

import argparse
import json
import os
from pathlib import Path
from typing import Annotated

import pandas as pd
from langchain_core.output_parsers import StrOutputParser
from langchain_core.prompts import ChatPromptTemplate
from langchain_core.runnables import Runnable
from langchain_openai import ChatOpenAI
from pydantic import BaseModel, ConfigDict, StringConstraints, ValidationError, field_validator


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

    model_config = ConfigDict(extra="forbid") # reject any additional fields

    target_column: str # define target col
    filter_value: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1)]

    # emsure LLM has selected a recognised column in AE schema
    @field_validator("target_column")
    @classmethod
    def validate_target_column(cls, value: str) -> str:
        if value not in AE_SCHEMA:
            raise ValueError("Choose a column from the AE schema.")
        return value

QUERY_PROMPT = ChatPromptTemplate.from_messages(
    [
        (
            "system",
            "Translate the user's question into a single adverse-event filter. "
            "Use this dataset schema: {schema}\n"
            "Return a JSON object with exactly the keys target_column and filter_value. "
            "Choose one listed column. Express filter_value as a literal string. "
            "For a category, use its recorded value, such as Y or N for flags. "
            "For a date, use YYYY-MM-DD or the exact recorded datetime. "
            "Severity (AESEV) describes intensity. Seriousness (AESER) is a separate flag. "
            "Default to AETERM for reported event names and AESOC for primary organ class. "
            "The result will be the count and list of participants with at least one matching AE. "
            "If the request cannot be answered with one filter and a participant count or list, return "
            '{{"error": "unsupported question"}}.',
        ),
        ("human", "{question}"),
    ]
)


class ClinicalTrialDataAgent:
    """Use a language model to choose the filter, then query the data locally."""

    def __init__(self, events: pd.DataFrame, model: Runnable) -> None:
        if "USUBJID" not in events:
            raise ValueError("The AE dataset needs USUBJID to identify participants.")

        self.events = events
        schema = {}
        for column, (description, match_mode) in AE_SCHEMA.items():
            if column in events:
                field = {"description": description, "match": match_mode}
                if match_mode == "category":
                    field["values"] = sorted(events[column].dropna().astype("string").unique())
                schema[column] = field
        self.query_chain = QUERY_PROMPT.partial(schema=json.dumps(schema)) | model | StrOutputParser()

    def parse_question(self, question: str) -> AEQuery:
        response = self.query_chain.invoke({"question": question})
        return AEQuery.model_validate_json(response)

    def execute_query(self, query: AEQuery) -> dict[str, int | list[str]]:
        column = query.target_column
        if column not in self.events:
            raise ValueError(f"{column} is unavailable in the loaded AE dataset.")

        values = self.events[column].astype("string").str.strip().str.casefold()
        value = query.filter_value.casefold()
        match_mode = AE_SCHEMA[column][1]
        if match_mode == "contains":
            matches = values.str.contains(value, regex=False, na=False)
        elif match_mode == "date":
            matches = values.eq(value) | values.str.startswith(f"{value}t", na=False)
        else:
            matches = values.eq(value)

        subject_ids = sorted(self.events.loc[matches.fillna(False), "USUBJID"].dropna().unique().tolist())
        return {"count": len(subject_ids), "subject_ids": subject_ids}

    def ask(self, question: str) -> dict[str, int | list[str]]:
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
        parser.error("Set OPENAI_API_KEY to run live queries, or run test_gen_ai.py for offline examples.")
    if not args.model:
        parser.error("Choose an OpenAI model with --model or the OPENAI_MODEL environment variable.")

    events = pd.read_csv(args.data, dtype="string")
    model = ChatOpenAI(model=args.model).bind(response_format={"type": "json_object"})
    agent = ClinicalTrialDataAgent(events, model)
    try:
        result = agent.ask(args.question)
    except ValidationError:
        parser.error("Ask a question that can be answered with one supported AE field and value.")
    except ValueError as error:
        parser.error(str(error))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
