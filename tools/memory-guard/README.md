# MemoryGuard for Windows

MemoryGuard is a small, read-only PowerShell probe for physical RAM, optional NVIDIA GPU memory, and configurable process-name/path/command-line matches. It is intended for quick checks before starting resource-heavy work.

## Requirements

- Windows PowerShell 5.1 or PowerShell 7+
- No third-party PowerShell modules
- NVIDIA GPU readings are optional and require `nvidia-smi.exe` to be available on `PATH`

## Run

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\MemoryGuard.ps1
```

To skip GPU detection:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\MemoryGuard.ps1 -SkipGpu
```

Process matching patterns and warning thresholds can be overridden:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\MemoryGuard.ps1 `
  -ClaudePattern '(?i)claude|stream-json' `
  -DshPattern '(?i)your-harness-name' `
  -DtPattern '(?i)your-tutor-name' `
  -RamWarnGiB 3 -ClaudeWarnCount 4 -GpuWarnPercent 85
```

## Readings and limitations

- RAM is read from .NET `ComputerInfo`, with Windows CIM as a fallback. PowerShell's `1GB` unit is 1 GiB, so output is labelled GiB.
- Process counts are pattern matches, not guaranteed counts of unique application windows or user sessions. CIM process visibility can be restricted by the host or sandbox.
- GPU memory is read from the first GPU reported by `nvidia-smi`. Other vendors and multi-GPU aggregation are not included.
- Unavailable or invalid readings are reported as unknown and result in `PARTIAL`; they are never converted to zero.
- The script only reads system information. It does not write files, change settings, or stop processes. It is a snapshot, not a continuous monitor or a guarantee against resource pressure.

## License

MIT. See [LICENSE](LICENSE).

