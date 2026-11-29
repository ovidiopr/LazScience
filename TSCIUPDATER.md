# TSciUpdater

`TSciUpdater` is a non-visual component that looks for new releases of an application on GitHub. It asks the GitHub API for the latest release in a background thread, compares its tag with the version of the running program, and reports the result through a single event. It shows no messages of its own: the application decides what to tell the user and what to do (typically, open the release page).

Unit: `uSciUpdater.pas`

---

## How it works

- The release is read from `https://api.github.com/repos/<RepoOwner>/<Repository>/releases/latest` (or from the release list when `IncludePrereleases` is True).
- The request is made with **`curl`** through `RunCommand`, so no TLS library has to be shipped with the application. `curl` is part of Windows 10/11 and macOS; Linux packages should declare it as a dependency. On Windows the request is repeated with `--ssl-no-revoke` when the certificate revocation server cannot be reached (for example behind a proxy).
- Versions are compared number by number, so `v4.1.0`, `4.1` and `4.1.0.0` are equal and `4.10` is newer than `4.9`.
- The current version is the `FileVersion` of the executable's version information (Project Options → Version Info), unless `Version` is set.
- The release page reported in `ReleaseURL` is accepted only if it belongs to the repository; otherwise the releases page of the repository is used.
- At run time, when the component is loaded from a form, the first check is queued until the application is running. It runs only if `CheckAtStartup` is True and at least `CheckInterval` hours have passed since the last successful check.
- When the component is destroyed while a check is running, the result of that check is dropped.

---

## Published properties

| Property | Default | Description |
|---|---|---|
| `RepoOwner: String` | | GitHub user or organisation that owns the repository. |
| `Repository: String` | | Repository name. |
| `Version: String` | empty | Version of the running program; empty reads `FileVersion` from the executable. |
| `CheckAtStartup: Boolean` | True | Check automatically after start-up. Stored in the INI file when one is set. |
| `CheckInterval: Integer` | 24 | Minimum time between automatic checks, in hours. |
| `IncludePrereleases: Boolean` | False | Also consider pre-releases. |
| `IniFileName: String` | empty | INI file for `CheckAtStartup`, the time of the last check and the skipped version. Empty stores nothing. Setting it at run time reads the stored values at once. |
| `IniSection: String` | `Updates` | Section of the INI file. |
| `OnCheckDone: TSciUpdateEvent` | | Called in the main thread when a check finishes. |

## Public members

| Member | Description |
|---|---|
| `procedure CheckNow(Manual: Boolean)` | Starts a check; ignored while another one is running. `Manual` is passed back to `OnCheckDone`. |
| `function ReleasesPage: String` | `https://github.com/<RepoOwner>/<Repository>/releases`. |
| `CurrentVersion: String` | Version of the running program. |
| `LatestVersion: String` | Tag of the latest release found. |
| `ReleaseURL: String` | Page of that release. |
| `ReleaseNotes: String` | Release description, as written on GitHub (Markdown). |
| `ErrorText: String` | Reason of the last failure. |
| `Checking: Boolean` | A check is running. |
| `SkippedVersion: String` | Version the user chose to skip; automatic checks report it as up to date. Stored in the INI file. |

## Events

```pascal
type
  TSciUpdateStatus = (usNewVersion, usUpToDate, usFailed);
  TSciUpdateEvent = procedure(Sender: TObject; Status: TSciUpdateStatus;
    Manual: Boolean) of object;
```

## Example

```pascal
procedure TMainForm.FormCreate(Sender: TObject);
begin
  Updater.IniFileName := GetAppConfigFile(False);
  mnuCheckAtStartup.Checked := Updater.CheckAtStartup;
end;

procedure TMainForm.mnuCheckUpdatesClick(Sender: TObject);
begin
  Updater.CheckNow(True);
end;

procedure TMainForm.UpdaterCheckDone(Sender: TObject; Status: TSciUpdateStatus;
  Manual: Boolean);
begin
  case Status of
    usNewVersion:
      if MessageDlg(Format('Version %s is available (you have %s). Open the download page?',
        [Updater.LatestVersion, Updater.CurrentVersion]), mtInformation, [mbYes, mbNo], 0) = mrYes then
        OpenURL(Updater.ReleaseURL);
    usUpToDate:
      if Manual then
        ShowMessage('You have the latest version.');
    usFailed:
      if Manual then
        ShowMessage('Could not check for updates: ' + Updater.ErrorText);
  end;
end;
```

## Notes

- Tag releases as `vMAJOR.MINOR.PATCH` and keep the same numbers in the project's version information, because the comparison uses `FileVersion`.
- GitHub allows 60 anonymous API requests per hour and address, far more than an update check needs.
