#!/usr/bin/env python3
"""Build the pmcp log card (a separate SD card) from the pinned M.I.B. 3.6.0 zip. Host tool.

  python3 -I build_logcard.py OUT_DIR

In GEM the SD card is read-only, so the AA and CarPlay logs saved in the unit (pmcp.sh aa-log-save, cp-log-save) reach a computer through this
card: it runs in update mode like the rescue card, but only READS the unit. Output = the M.I.B. 3.6.0 tree as in the zip
(build_rescue.mib_card: same pinned zip, same checks), armed, with one block appended to Launcher/stuff.sh that runs
pmcp-logs/pmcp-logs.sh at the end (the card is writable then), plus PMCP_LOGS_README.txt. No rescue script, no installer.
"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))   # python3 -I leaves the script directory out
from build_rescue import FW, HERE, mib_card, write_manifest  # noqa: E402

STUFF_TAIL = """
# >>> pmcp log card: the card is writable now (M.I.B. remounted it); copy the saved AA and CarPlay logs to it, read-only on the unit
if [ -f ${2}/pmcp-logs/pmcp-logs.sh ]; then
\t/bin/ksh ${2}/pmcp-logs/pmcp-logs.sh ${2}
fi
# <<< pmcp
"""

README = """LOG CARD: copy pmcp's CarPlay, Android Auto and wireless CarPlay logs to this card (VW MHI2 %(id)s, M.I.B. 3.6.0)
=====================================================================================================

It only READS pmcp's files. To run, it starts M.I.B. 3.6.0 in update mode, as the M.I.B. install did: the unit
re-installs M.I.B. 3.6.0 on the way and M.I.B. writes its backup of the unit to this card (folder backup/).

1. Right after the problem, in the SAME start (no restart, the logs live in RAM): insert your pmcp install card
   (card 1) in SD1, open GEM -> =>M.I.B.<= -> pmcp_advanced -> diagnostics and press
   "CP save log: copy this start's CarPlay log to the unit (for the log card)".
   Android Auto: pmcp_advanced -> aa_advanced -> "AA save log: copy this start's AA log to the unit (for the log card)".
   Then take card 1 out.
2. Insert THIS card in SD1 (no other card in the car) and wait up to 60 s. The unit enters update mode by itself:
   answer Continue if asked, and do NOT pull the card while it updates.
3. When the normal screen is back, remove the card. On a computer, PMCP_LOGS/PMCP_LOGS_RESULT.txt ends with
   "RESULT=OK" ("RESULT=NO_LOGS": step 1 was missed).
4. Send ONLY the PMCP_LOGS folder (zipped), never the backup/ folder. The logs are NOT masked: they hold Bluetooth and
   Wi-Fi addresses, device names and serial numbers. Do not attach them to a public issue.
   See the release notes for how to share logs privately.

What it copies: the saved CarPlay and AA logs, pmcp's boot and GEM logs, /mnt/ota/pmcp/logs, the newest 10
SmartPhoneIntegrator dumps and wireless CarPlay's (WL) logs and state files. Never WL's pairing keys, car identity or
Wi-Fi settings. A second run never overwrites (new folders get -2, -3 ...).

Again: M.I.B. disarms the card after each use (Swdlautorun.txt -> _Swdlautorun.txt). Rename _Swdlautorun.txt back to
Swdlautorun.txt on a computer to use it again.

USB stick (optional, not yet tested): copy the same files to a FAT32 stick of at most 32 GB, with no card in either SD
slot. If the update does not start by itself, start it from the unit's software update menu. Please tell us whether it
worked.

After the logs were sent: GEM main screen (card 1 in SD1),
"4. Delete saved logs: CarPlay and Android Auto (after the log card copied them)".
"""


def main():
    out = pathlib.Path(sys.argv[1])
    mib_card(out, "", STUFF_TAIL)
    (out / "pmcp-logs").mkdir()
    (out / "pmcp-logs/pmcp-logs.sh").write_bytes((HERE / "logcard/pmcp-logs.sh").read_bytes())
    (out / "PMCP_LOGS_README.txt").write_text(README % {"id": FW["id"]})
    if (out / "pmcp").exists() or (out / "pmcp-rescue").exists():
        sys.exit("log card must not contain the pmcp installer or the rescue script")
    write_manifest(out, "PMCP_LOGS_MANIFEST.txt", ("stuff.sh", "pmcp-logs", "Swdlautorun", "metainfo2", "finalScript"))


if __name__ == "__main__":
    main()
