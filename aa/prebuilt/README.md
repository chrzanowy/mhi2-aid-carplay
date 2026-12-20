# Prebuilt Android Auto binaries (QNX 6.5, armv7)

`installer/build_sd.py` takes these three files only with the SHA-256 below, so `install.sh` needs no QNX toolchain.
Rebuild them with Docker (image `qnx65-armv7-toolchain:8.5`); two builds must give the same bytes.

Provenance:
- gal hook and `dmdt_flush` sources: [MacsInSpace/mib-cluster-map](https://github.com/MacsInSpace/mib-cluster-map) commit
  `07361db860b1d09e3901e9002b4222889a8a8c18` (`COMMIT=` in `aa/hook/build.sh`), plus the pmcp patches in `aa/hook/`;
- toolchain: Docker image `qnx65-armv7-toolchain:8.5`, image ID
  `sha256:1d63142818e84ae3d10c0774ac455ee0e527e7b4e600410b58d581536aade028`
  (`docker image inspect --format '{{.Id}}' qnx65-armv7-toolchain:8.5` on the build machine).

| File | Built by | SHA-256 | Size |
|---|---|---|---|
| `libgal_hook.so` | `aa/hook/build.sh <out> gamma` (MacsInSpace mib-cluster-map gal hook at the pinned commit + pmcp patches, GPL-3.0; AID map scale 2026-12-20: patch_scale.py, DPI from /mnt/persist/pmcp/AID_SCALE_AA (100/90/80 = 138/124/110) and per-step card insets GAL_PMCP_INSETS_90/_80, tag -pmcp-g4, was `8cf95553…` 144862 B; A254-AA: hook log batched once a second from its own thread, rotated to .1, rg raw dump on /mnt/ota; A253-AA `ec819273…`: rg status text in English, was `c92a4c3e…` (same build reproduces it); A166: + raw navigation dump; A171 (AA 1.1): + road name, lanes and destination into the rg mailbox; AA 1.0 of v1.6.0 was `bdd76a85…`, 132823 B; A166 card b542b2d4 `0340ccca…`, 136636 B; v1.7.0/v1.7.1 `cbf2e388…`, 141023 B; A203-AA: patch_reassert.py, the cluster re-granted after a main-screen focus change, off unless GAL_PMCP_SEC_REASSERT, tag -pmcp-g3, was `dedd6452…` 141514 B; A185: review A176 fixes, file writes outside the rg mutex) | `7e1c0eba496b734b3459e1a0e91daeba4fdbeb75238d7405671ee7a43d3fa260` | 146440 |
| `libdmdt_flush.so` | `aa/hook/build.sh` (MacsInSpace `dmdt_flush`) | `4e3202f0f41b5ad5a96d86ff49adbe574ce550f7b168c9a5f385069ca0e5222f` | 5328 |
| `aa-most-feeder` | `aa/feeder/build.sh <out>` (A256-AA: feeder 202612172300 (v24) = v23 with the direct output as the only one: the ring output, the bridge it started, pacing, the ACK byte budget, the K/C IDR requests and PMCP_AA_OUTPUT removed (user 2026-12-17, with mathsls's bridge); A255-AA: feeder 202612091900 (v23) `2b28911f…` 76840 B = v22 + the settings page switch AID_MAP_OFF and CP's A251 late-AU counters; v22 `daadab82…` 72520 B (A254-AA): feeder 202611282307 (v22) = v21 + logs in /mnt/ota/pmcp/logs/aa instead of /ramdisk, capture at most 1 MB; v21 `cd510e8d…` 71492 B (A253-AA): feeder 202611282223 (v21) = v20 with every status/event text in English and the date version, behaviour unchanged; v20 `9f6ea69e…` 71984 B (A252-AA) = v19 + PTS steps of at least 2 ms (no AU one tick after the previous one) + the 8 MB replay record kept only in the reclaim window; v19 `48d6fc56…` 70840 B (A236-AA) = v18 + after a MOST reclaim the stream is replayed from the last IDR, so the AID decodes the phone's own pictures again; v18 `b574ffe9…` 68628 B (A235-AA) = v17 + the guardian forked before the dmdt release, so a feeder killed in the first second still gives MOST back; v17 `7a578e1a…` 68512 B = v16 + keep-alive pictures while the phone is silent, `h264_ka.c`; v16 `58ded602…` 62456 B = v15 + priority 14 against the reverse camera + MOST owner file `/ramdisk/most-src/isotx2`; v15 `395d99b7…` 58656 B = v1.7.x (MOST reclaim after boot); v14 `0003c60c…` 56900 B = Android Auto 1.0 of v1.6.0; v10 c5f8b0ef was the 0.1 alpha of v1.5.x) | `7481fd439e6b2cb45c3b309b47e770ad113f7b518d60c7bdb156840d1fdefc4d` | 66096 |

The settings files `aa/unit/gal-hook-gamma.conf`, `aa/unit/feeder-gamma.conf` and `aa/unit/gal.wrapper.sh` still say
"experimental" in their comments. That wording is historical: the files are pinned by hash, and the AA set id on the
unit (AA_BOOT) is built from them, so changing a comment would turn every installed set into an "old" one.
