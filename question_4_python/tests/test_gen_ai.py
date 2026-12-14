"""Test Q4 offline or use a live model for the three example queries."""

import argparse
import csv
import json
import os
import sys
import unittest
from datetime import datetime, timezone
from importlib import import_module
from pathlib import Path

import pandas as pd
from langchain_core.runnables import Runnable, RunnableLambda
from langchain_openai import ChatOpenAI
from pydantic import ValidationError


QUESTION_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(QUESTION_DIR))
gen_ai = import_module("01_gen_ai")
ClinicalTrialDataAgent = gen_ai.ClinicalTrialDataAgent
DATA_PATH = QUESTION_DIR / "adae.csv"


class ConciseTestResult(unittest.TextTestResult):
    def __init__(self, stream, descriptions, verbosity):
        super().__init__(stream, descriptions, verbosity=0)
        self.show_passes = verbosity > 1

    def getDescription(self, test):
        return test.id().rsplit(".", 1)[-1].removeprefix("test_").replace("_", " ").capitalize()

    def addSuccess(self, test):
        super().addSuccess(test)
        if self.show_passes:
            self.stream.writeln(f"{self.getDescription(test)}: PASSED")


class ClinicalTrialDataAgentTests(unittest.TestCase):
    example_model: Runnable | None = None

    @classmethod
    def setUpClass(cls) -> None:
        """Load the AE CSV for the agent and for independent expected results."""
        cls.events = pd.read_csv(DATA_PATH, dtype="string")
        with DATA_PATH.open(newline="", encoding="utf-8") as source:
            cls.raw_events = list(csv.DictReader(source))

    def test_basic_event_filters(self) -> None:
        """Verify counts and unique participant IDs for severity, term, and organ class."""
        examples = [
            ("Which participants had moderate adverse events?", "AESEV", "MODERATE", 136),
            ("Which participants reported headache?", "AETERM", "HEADACHE", 16),
            ("Which participants had cardiac adverse events?", "AESOC", "CARDIAC", 44),
        ]
        for question, column, value, expected_count in examples:
            with self.subTest(question=question):
                response = json.dumps({"target_column": column, "filter_value": value})
                agent = ClinicalTrialDataAgent(self.events, RunnableLambda(lambda _: response))
                result = agent.ask(question)
                expected_ids = sorted(
                    {row["USUBJID"] for row in self.raw_events if value.casefold() in row[column].casefold()}
                )
                self.assertEqual(result, {"count": expected_count, "subject_ids": expected_ids})

    def test_invalid_model_output(self) -> None:
        """Check the errors for malformed JSON, invalid filters, and unsupported questions."""
        cases = [
            ('{"target_column": "UNKNOWN_COLUMN", "filter_value": "01"}', ValidationError),
            ('{"target_column": "AESEV", "filter_value": "  "}', ValidationError),
            ('{"error": "unsupported question"}', ValueError),
            ("not JSON", json.JSONDecodeError),
        ]
        for response, expected_error in cases:
            with self.subTest(response=response):
                agent = ClinicalTrialDataAgent(self.events, RunnableLambda(lambda _: response))
                with self.assertRaises(expected_error) as caught:
                    agent.ask("Ask about adverse events")
                self.assertIs(type(caught.exception), expected_error)

    def test_empty_results(self) -> None:
        """Return zero participants for a valid category absent from the input."""
        events = self.events.loc[self.events["AESOD"] == "N", ["USUBJID", "AESOD"]]
        response = '{"target_column": "AESOD", "filter_value": "Y"}'
        agent = ClinicalTrialDataAgent(events, RunnableLambda(lambda _: response))

        self.assertEqual(
            agent.ask("Which participants had an adverse event associated with overdose?"),
            {"count": 0, "subject_ids": []},
        )

    def test_compound_questions(self) -> None:
        """Reject compound severity and organ class questions before calling the model."""
        model_calls = []

        def partial_response(prompt):
            model_calls.append(prompt)
            return '{"target_column": "AESEV", "filter_value": "SEVERE"}'

        agent = ClinicalTrialDataAgent(self.events, RunnableLambda(partial_response))
        questions = [
            "Which participants had severe cardiac adverse events?",
            "Which participants with vascular disorders had mild events?",
        ]
        for question in questions:
            with self.subTest(question=question):
                with self.assertRaisesRegex(ValueError, "single adverse event filter"):
                    agent.ask(question)
        self.assertEqual(model_calls, [])

    def test_literal_text(self) -> None:
        """Treat characters such as .* as literal text in an event term search."""
        response = '{"target_column": "AETERM", "filter_value": ".*"}'
        agent = ClinicalTrialDataAgent(self.events, RunnableLambda(lambda _: response))
        self.assertEqual(agent.ask("Find the reported term .*"), {"count": 0, "subject_ids": []})

    def test_schema_coverage(self) -> None:
        """Check that the schema describes exactly the columns in the supplied CSV."""
        self.assertEqual(set(gen_ai.AE_SCHEMA), set(self.events.columns))

    def test_example_queries(self) -> None:
        """Verify the filter, count, and participant IDs for each example."""
        cases = [
            ("Which participants had an adverse event that required hospitalisation?", "AESHOSP", "Y", 19),
            ("Which participants had at least one adverse event that fully resolved?",
             "AEOUT", "RECOVERED/RESOLVED", 161),
            ("Which participants had an adverse event start on study day 1?", "AESTDY", "1", 13),
        ]
        for question, column, value, expected_count in cases:
            with self.subTest(column=column):
                print(f"\nQuestion: {question}", flush=True)
                model = self.example_model
                if model is None:
                    response = json.dumps({"target_column": column, "filter_value": value})
                    model = RunnableLambda(lambda _: response)
                agent = ClinicalTrialDataAgent(self.events, model)
                query = agent.parse_question(question)
                result = agent.execute_query(query)
                print(json.dumps(result, indent=2), flush=True)

                expected_ids = sorted({row["USUBJID"] for row in self.raw_events if row[column] == value})
                self.assertEqual(query.target_column, column)
                self.assertEqual(query.filter_value.casefold(), value.casefold())
                self.assertEqual(result, {"count": expected_count, "subject_ids": expected_ids})
                print(f"{column} = {value} ({expected_count} participants): PASSED", flush=True)

    def test_calendar_dates(self) -> None:
        """Match date-only values and timestamps on the requested calendar date."""
        events = pd.DataFrame(
            {
                "USUBJID": ["01", "02", "03", "04"],
                "AESTDTC": ["2024-01-02", "2024-01-02T09:30", "2024-01-03", None],
            }
        )
        response = '{"target_column": "AESTDTC", "filter_value": "2024-01-02"}'
        agent = ClinicalTrialDataAgent(events, RunnableLambda(lambda _: response))
        self.assertEqual(
            agent.ask("Which participants had an AE begin on January 2, 2024?"),
            {"count": 2, "subject_ids": ["01", "02"]},
        )


def main() -> None:
    """Run the suite, optionally using OpenAI for the three example queries."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", help="Use OpenAI for the three examples.")
    parser.add_argument("--model", default=os.environ.get("OPENAI_MODEL"), help="OpenAI model ID.")
    parser.add_argument("-v", "--verbose", action="store_true", help="Show each test's result.")
    args = parser.parse_args()

    if args.live:
        if not os.environ.get("OPENAI_API_KEY"):
            parser.error("Set OPENAI_API_KEY to run the live examples.")
        if not args.model:
            parser.error("Choose a model with --model or OPENAI_MODEL.")
        ClinicalTrialDataAgentTests.example_model = ChatOpenAI(model=args.model).bind(
            response_format={"type": "json_object"}
        )
        print(f"Model: {args.model}", flush=True)
        print(f"Run time (UTC): {datetime.now(timezone.utc).isoformat(timespec='seconds')}", flush=True)

    runner = unittest.TextTestRunner(
        verbosity=2 if args.verbose else 1, resultclass=ConciseTestResult
    )
    unittest.main(argv=[sys.argv[0]], testRunner=runner)


if __name__ == "__main__":
    main()
