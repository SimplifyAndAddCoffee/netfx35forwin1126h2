# Deploying with PDQ Deploy

---

## Option 1: PDQ Deploy Install Step (Recommended)

1. Place the full `netfx35for26h2` folder in your PDQ Repository (for example `$(Repository)\netfx35for26h2\`).
2. Create a new Package and add an **Install** step:
   - **Install File**: `$(Repository)\netfx35for26h2\Install-NetFx35.bat`
   - **Include Entire Directory**: **CHECKED** *(critical — copies `Install-NetFx35.ps1` and `sxs\*` into `exec\`)*
   - **Parameters**: *(optional — PDQ unattended mode is auto-detected; you may pass `/norestart` or `/wcf`)*
   - **Success Codes**: `0,3010`
3. **Options** tab:
   - **Run As**: `Deploy User` (or `Local System`)
4. **Conditions** tab *(recommended)*:
   - **OS**: Windows 11
   - **OS Architecture**: 64-bit
5. *(Optional)* Add a **Reboot** step if you want automatic restarts when the Install step exits with `3010`.

---

## Option 2: PDQ Deploy Command Step

Use [PDQ-CommandStep.bat](PDQ-CommandStep.bat):

- **From a UNC / PDQ Repository share (no attached files needed)**:
  1. Copy the contents of `pdq\PDQ-CommandStep.bat` into a PDQ **Command** step.
  2. Set `SOURCE_DIR` near the top:
     ```bat
     set "SOURCE_DIR=\\YourServer\PDQRepo\netfx35for26h2"
     ```
  3. Set **Run As** to `Deploy User` (must have read access to the share; the script copies/reassembles payloads locally into `C:\Windows\Temp` before running DISM).
  4. Set **Success Codes** to `0,3010`.

- **Or call `Install-NetFx35.bat` directly in a one-line Command Step**:
  ```bat
  "\\YourServer\PDQRepo\netfx35for26h2\Install-NetFx35.bat" /pdq /norestart /source:"\\YourServer\PDQRepo\netfx35for26h2"
  ```

---

## Option 3: PDQ Deploy PowerShell Step

Use [PDQ-PowerShellStep.ps1](PDQ-PowerShellStep.ps1):

1. Add a **PowerShell** step in PDQ Deploy.
2. Either select `pdq\PDQ-PowerShellStep.ps1` as the `.ps1` file OR paste its contents inline.
3. Either:
   - Set `$SourceDir = '\\YourServer\PDQRepo\netfx35for26h2'` at the top of the script (with **Run As**: `Deploy User`), **OR**
   - Leave `$SourceDir = ''` and attach the `sxs\*` files (and optionally `Install-NetFx35.ps1`) in the step's **Files** field.
4. Set **Success Codes** to `0,3010`.

---

## Exit Codes & Logs

| Exit Code | Meaning |
| :--- | :--- |
| `0` | `.NET Framework 3.5` installed and verified; no reboot required |
| `3010` | Installed successfully; reboot required to complete activation |
| `2` | Source files not found (check "Include Entire Directory" or `SOURCE_DIR`) |
| `5` | Not running elevated (check "Run As" in PDQ Deploy) |
| `13` | Payload integrity / SHA-256 verification failed |

Detailed logs are written to the target machine's `%TEMP%\NetFx35-26H2-Install_*.log` (and `.dism.log`) or `C:\Windows\Temp\NetFx35-26H2-PDQ_*.dism.log`, in addition to full live progress in PDQ Deploy's Output Log.
