"""Check an isolated Simulator probe. Apple service availability is reported separately."""
from pathlib import Path
import sys

if __name__ == "__main__":
    text = Path(sys.argv[1]).read_text(encoding="utf-8")
    values = dict(line.split(": ", 1) for line in text.splitlines() if ": " in line)
    assert abs(float(values["Imported audio duration"]) - 21.6) < 0.2, "Incorrect import"
    assert float(values["AVAudioPlayer elapsed seconds"]) > 0.45, "Playback did not advance"
    assert values["Temporary import removed"] == "true", "Import still present"
    expected = "progress, filtered, off-route, rejoined, confirming, arrived"
    assert values["Injected position checks"] == expected, "Position replay failed"
    print("Import, playback, deletion and six location checks passed.")
    if "MKLocalSearch public matches" not in values or "MKDirections routes" not in values:
        print("::warning::The public MapKit service probe was inconclusive. See the text report.")
    else:
        assert values["Preview without location"] == "true", "Unexpected location request"
        assert values["Route within controls"].startswith("true "), "The map obscures part of the trip"
