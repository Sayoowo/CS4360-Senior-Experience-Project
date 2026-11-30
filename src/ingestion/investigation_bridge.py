from src.ingestion.queue import AlertQueue
from src.ingestion.replay import AlertReplay
from src.ingestion.handoff import AlertHandoff
from src.ingestion.result import InvestigationResult


def investigate_records(ds, records):
    """Process selected replay records through the ingestion queue."""

    queue = AlertQueue()
    replay = AlertReplay(queue, anomalies_only=True)

    replay.replay(records)

    handoff = AlertHandoff(queue)

    if not handoff.has_pending_alerts():
        return queue

    try:
        probabilities, reasons, _ = ds.run_agent()
    except Exception:
        for alert in queue.get_pending_alerts():
            queue.mark_failed(alert.alert_id)
        raise

    while handoff.has_pending_alerts():
        alert = handoff.get_next_pending()

        try:
            index = alert.record_index

            verdict, confidence = ds.agent.verdict(
                probabilities[index]
            )

            result = InvestigationResult(
                alert_id=alert.alert_id,
                verdict=verdict,
                confidence_score=float(confidence),
                explanation=reasons[index],
            )

            queue.add_result(result)

        except Exception:
            queue.mark_failed(alert.alert_id)
            raise

    return queue
