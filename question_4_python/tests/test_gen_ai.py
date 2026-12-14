"""Run three assessment examples with deterministic model responses."""

import csv
import json
import sys
import unittest
from importlib import import_module
from pathlib import Path

import pandas as pd
from langchain_core.runnables import RunnableLambda
from pydantic import ValidationError


QUESTION_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(QUESTION_DIR))
gen_ai = import_module("01_gen_ai")
ClinicalTrialDataAgent = gen_ai.ClinicalTrialDataAgent
DATA_PATH = QUESTION_DIR / "adae.csv"


class ClinicalTrialDataAgentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.events = pd.read_csv(DATA_PATH, dtype="string")
        with DATA_PATH.open(newline="", encoding="utf-8") as source:
            cls.raw_events = list(csv.DictReader(source))

    def test_basic_event_filters(self) -> None:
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

    def test_invalid_model_output_is_rejected(self) -> None:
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

    def test_valid_unobserved_category_returns_zero_matches(self) -> None:
        events = self.events.loc[self.events["AESOD"] == "N", ["USUBJID", "AESOD"]]
        response = '{"target_column": "AESOD", "filter_value": "Y"}'
        agent = ClinicalTrialDataAgent(events, RunnableLambda(lambda _: response))

        self.assertEqual(
            agent.ask("Which participants had an adverse event associated with overdose?"),
            {"count": 0, "subject_ids": []},
        )

    def test_explicit_severity_and_organ_class_require_two_filters(self) -> None:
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

    def test_filter_text_is_literal(self) -> None:
        response = '{"target_column": "AETERM", "filter_value": ".*"}'
        agent = ClinicalTrialDataAgent(self.events, RunnableLambda(lambda _: response))
        self.assertEqual(agent.ask("Find the reported term .*"), {"count": 0, "subject_ids": []})

    def test_schema_covers_the_ae_dataset(self) -> None:
        self.assertEqual(set(gen_ai.AE_SCHEMA), set(self.events.columns))

    def test_three_example_queries(self) -> None:
        cases = [
            ("Which participants had an adverse event that required hospitalisation?", "AESHOSP", "Y", 19),
            ("Which participants had at least one adverse event that fully resolved?",
             "AEOUT", "RECOVERED/RESOLVED", 161),
            ("Which participants had an adverse event start on study day 1?", "AESTDY", "1", 13),
        ]
        for question, column, value, expected_count in cases:
            with self.subTest(column=column):
                response = json.dumps({"target_column": column, "filter_value": value})
                agent = ClinicalTrialDataAgent(self.events, RunnableLambda(lambda _: response))
                expected_ids = sorted({row["USUBJID"] for row in self.raw_events if row[column] == value})
                result = agent.ask(question)
                self.assertEqual(result, {"count": expected_count, "subject_ids": expected_ids})
                print(f"\n{question}\n{json.dumps(result)}", flush=True)

    def test_calendar_date_matches_dated_and_timed_records(self) -> None:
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


if __name__ == "__main__":
    unittest.main()
