"""Replay every published investigation through an already-running, disposable QA server."""
from json import dumps, load
from os import environ
from urllib.error import HTTPError
from urllib.request import Request, urlopen

ORIGIN = environ.get("TEST_ORIGIN", "http://127.0.0.1:8000")


def request(route, body=None, *, expected=None, optional=None):
    data = dumps(body).encode() if body is not None else None
    req = Request(ORIGIN + route, data=data, headers={"Content-Type": "application/json"})
    try:
        with urlopen(req, timeout=60) as response:
            value = load(response)
    except HTTPError as err:
        value = load(err)
        if value.get("code") and value["code"] in (expected, optional):
            return value
        raise AssertionError((route, body, value)) from err
    if expected:
        raise AssertionError(("Expected a database error", expected, body, value))
    return value


def verify():
    quests = [q for q in request("/api/quests") if q["mode"] == "investigation"]
    for q in quests:
        quest_id = q["id"]
        walkthrough = q["walkthrough"]
        assert walkthrough, quest_id
        request("/api/reset", {"id": quest_id, "scale": walkthrough[0].get("scale", "small")})
        for index, step in enumerate(walkthrough):
            if index and step.get("scale"):
                request("/api/reset", {"id": quest_id, "scale": step["scale"]})
            request("/api/run", {"id": quest_id, "sql": step["sql"],
                                 "action": step.get("action", "run"), "session": step.get("session", "A")},
                    expected=step.get("expectedError"), optional=step.get("optionalError"))
        # SQL history alone does not demonstrate a learner's interpretation.
        submission = {"id": quest_id, "sql": q["solution"], "action": "submit", "note": ""}
        assert request("/api/run", submission).get("passed") is False, quest_id
        submission["note"] = "Verified the paired runs and recorded the observation for the course replay."
        result = request("/api/run", submission)
        assert result.get("passed"), (quest_id, result.get("feedback"))
        print(f"Verified investigation: {quest_id}", flush=True)
    print(f"{len(quests)} investigation walkthroughs passed.")


if __name__ == "__main__":
    verify()
