from types import SimpleNamespace

import pytest

from src.ingestion.investigation_bridge import investigate_records
from src.ingestion.queue import AlertQueue


class FakeDataset:
    name = "Test Dataset"

    def __init__(self):
        self.calls = 0
        self.agent = SimpleNamespace(verdict=self.verdict)

    def run_agent(self):
        self.calls += 1
        return (
            [0.95, 0.20, 0.80],
            [
                "Malicious behavior detected.",
                "Normal behavior detected.",
                "Suspicious behavior detected.",
            ],
            [False, False, True],
        )

    def verdict(self, probability):
        if probability >= 0.90:
            return "malicious", probability
        if probability >= 0.50:
            return "suspicious", probability
        return "benign", 1 - probability


def create_record(index=0, prediction=1):
    return {
        "dataset": "Test Dataset",
        "record_index": index,
        "anomaly_score": 5.0,
        "model_prediction": prediction,
        "alert_id": f"ALT-{index:05d}",
    }


def test_bridge_returns_alert_queue():
    queue = investigate_records(
        FakeDataset(), [create_record()]
    )
    assert isinstance(queue, AlertQueue)


def test_bridge_preserves_alert_id():
    queue = investigate_records(
        FakeDataset(), [create_record(2)]
    )
    assert queue.get_alert("ALT-00002").record_index == 2


def test_bridge_completes_alert():
    queue = investigate_records(
        FakeDataset(), [create_record()]
    )
    assert queue.get_alert("ALT-00000").status == "completed"
    assert len(queue.get_pending_alerts()) == 0


def test_bridge_stores_investigation_result():
    queue = investigate_records(
        FakeDataset(), [create_record()]
    )
    result = queue.get_result("ALT-00000")

    assert result.alert_id == "ALT-00000"
    assert result.verdict == "malicious"
    assert result.confidence_score == 0.95
    assert result.explanation == "Malicious behavior detected."
    assert result.completed_at


def test_bridge_processes_multiple_alerts():
    queue = investigate_records(
        FakeDataset(),
        [create_record(0), create_record(2)],
    )

    assert queue.size() == 2
    assert queue.get_result("ALT-00000").verdict == "malicious"
    assert queue.get_result("ALT-00002").verdict == "suspicious"
    assert len(queue.get_pending_alerts()) == 0


def test_bridge_skips_normal_predictions():
    queue = investigate_records(
        FakeDataset(),
        [create_record(0), create_record(1, prediction=0)],
    )

    assert queue.size() == 1
    assert queue.has_result("ALT-00000")


def test_bridge_handles_empty_batch():
    ds = FakeDataset()
    queue = investigate_records(ds, [])

    assert queue.is_empty()
    assert ds.calls == 0


def test_bridge_runs_agent_once_per_batch():
    ds = FakeDataset()

    investigate_records(
        ds, [create_record(0), create_record(2)]
    )

    assert ds.calls == 1


def test_bridge_preserves_record_order():
    queue = investigate_records(
        FakeDataset(),
        [create_record(2), create_record(0)],
    )

    assert [
        alert.alert_id for alert in queue.get_all_alerts()
    ] == ["ALT-00002", "ALT-00000"]


def test_bridge_rejects_duplicate_alert_ids():
    with pytest.raises(ValueError):
        investigate_records(
            FakeDataset(),
            [create_record(0), create_record(0)],
        )


def test_bridge_propagates_agent_failure():
    ds = FakeDataset()

    def fail():
        raise RuntimeError("Agent failure")

    ds.run_agent = fail

    with pytest.raises(RuntimeError, match="Agent failure"):
        investigate_records(ds, [create_record()])


def test_bridge_preserves_benign_verdict():
    queue = investigate_records(
        FakeDataset(), [create_record(1)]
    )

    result = queue.get_result("ALT-00001")

    assert result.verdict == "benign"
    assert result.confidence_score == 0.80
