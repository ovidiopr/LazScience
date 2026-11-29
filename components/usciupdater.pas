unit uSciUpdater;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, IniFiles, Process, FileUtil, fpjson, jsonparser,
  fileinfo, winpeimagereader, elfreader, machoreader;

type
  TSciUpdateStatus = (usNewVersion, usUpToDate, usFailed);

  TSciUpdateEvent = procedure(Sender: TObject; Status: TSciUpdateStatus;
    Manual: Boolean) of object;

  TSciUpdater = class;

  { TSciUpdateThread: asks GitHub for the latest release without blocking the interface }

  TSciUpdateThread = class(TThread)
  private
    FUpdater: TSciUpdater;
    FAPIURL: String;
    FPrereleases: Boolean;
    FManual: Boolean;
    FOk: Boolean;
    FVersion: String;
    FURL: String;
    FNotes: String;
    FError: String;
    procedure Done;
    procedure ReadRelease(Obj: TJSONObject);
  protected
    procedure Execute; override;
  public
    constructor Create(AUpdater: TSciUpdater; const AURL: String; Prereleases, Manual: Boolean);
  end;

  { TSciUpdater: looks for new releases of an application on GitHub }

  TSciUpdater = class(TComponent)
  private
    FRepoOwner: String;
    FRepository: String;
    FVersion: String;
    FIniFileName: String;
    FIniSection: String;
    FCheckAtStartup: Boolean;
    FCheckInterval: Integer;
    FIncludePrereleases: Boolean;
    FSkippedVersion: String;
    FLatestVersion: String;
    FReleaseURL: String;
    FReleaseNotes: String;
    FErrorText: String;
    FFileVersion: String;
    FThread: TSciUpdateThread;
    FOnCheckDone: TSciUpdateEvent;

    function GetCurrentVersion: String;
    function GetChecking: Boolean;
    function IsIniSectionStored: Boolean;
    procedure SetCheckAtStartup(Value: Boolean);
    procedure SetSkippedVersion(const Value: String);
    procedure SetIniFileName(const Value: String);
    procedure LoadSettings;
    procedure WriteValue(const Key, Value: String);
    function CanStore: Boolean;
    procedure StartupCheck(Data: PtrInt);
    procedure ThreadDone(T: TSciUpdateThread);
  protected
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure CheckNow(Manual: Boolean);
    function ReleasesPage: String;

    property CurrentVersion: String read GetCurrentVersion;
    property LatestVersion: String read FLatestVersion;
    property ReleaseURL: String read FReleaseURL;
    property ReleaseNotes: String read FReleaseNotes;
    property ErrorText: String read FErrorText;
    property Checking: Boolean read GetChecking;
    property SkippedVersion: String read FSkippedVersion write SetSkippedVersion;
  published
    property RepoOwner: String read FRepoOwner write FRepoOwner;
    property Repository: String read FRepository write FRepository;
    property Version: String read FVersion write FVersion;
    property CheckAtStartup: Boolean read FCheckAtStartup write SetCheckAtStartup default True;
    property CheckInterval: Integer read FCheckInterval write FCheckInterval default 24;
    property IncludePrereleases: Boolean read FIncludePrereleases write FIncludePrereleases default False;
    property IniFileName: String read FIniFileName write SetIniFileName;
    property IniSection: String read FIniSection write FIniSection stored IsIniSectionStored;
    property OnCheckDone: TSciUpdateEvent read FOnCheckDone write FOnCheckDone;
  end;

// Compares versions such as v4.1.0 and 4.1.0.0 number by number
function CompareVersions(const A, B: String): Integer;

procedure Register;

implementation

const
  DefaultSection = 'Updates';
  KeyCheckAtStartup = 'CheckAtStartup';
  KeyLastCheck = 'LastCheck';
  KeySkipVersion = 'SkipVersion';

procedure Register;
begin
  RegisterComponents('Science', [TSciUpdater]);
end;

function CompareVersions(const A, B: String): Integer;

  // Number Index of the version, missing ones are zero
  function Part(const S: String; Index: Integer): Integer;
  var
    i, k, Start: Integer;
    T: String;
  begin
    T := Trim(S);
    if (T <> '') and (T[1] in ['v', 'V']) then
      Delete(T, 1, 1);
    k := 0;
    Start := 1;
    for i := 1 to Length(T) + 1 do
      if (i > Length(T)) or (T[i] = '.') then
      begin
        if (k = Index) then
          Exit(StrToIntDef(Copy(T, Start, i - Start), 0));
        Inc(k);
        Start := i + 1;
      end;
    Result := 0;
  end;

var
  i: Integer;
begin
  Result := 0;
  for i := 0 to 3 do
  begin
    Result := Part(A, i) - Part(B, i);
    if (Result <> 0) then
      Exit;
  end;
end;

{ TSciUpdateThread }

constructor TSciUpdateThread.Create(AUpdater: TSciUpdater; const AURL: String;
  Prereleases, Manual: Boolean);
begin
  inherited Create(True);
  FreeOnTerminate := True;
  FUpdater := AUpdater;
  FAPIURL := AURL;
  FPrereleases := Prereleases;
  FManual := Manual;
  Start;
end;

procedure TSciUpdateThread.ReadRelease(Obj: TJSONObject);
begin
  FVersion := Obj.Get('tag_name', '');
  FURL := Obj.Get('html_url', '');
  FNotes := Obj.Get('body', '');
end;

procedure TSciUpdateThread.Execute;
var
  Curl, Output: String;
  Data: TJSONData;
  i, Best: Integer;
  Arr: TJSONArray;
begin
  FOk := False;
  // curl comes with Windows 10/11 and macOS; Linux packages must depend on it
  Curl := FindDefaultExecutablePath('curl');
  if (Curl = '') then
    FError := 'curl was not found'
  else
  begin
    FOk := RunCommand(Curl, ['-sSLf', '--max-time', '10', '-H', 'Accept: application/vnd.github+json',
      FAPIURL], Output, [poNoConsole], swoHide);
    {$IFDEF WINDOWS}
    // Schannel fails when the revocation server cannot be reached, e.g. behind a proxy
    if not FOk then
      FOk := RunCommand(Curl, ['--ssl-no-revoke', '-sSLf', '--max-time', '10', '-H',
        'Accept: application/vnd.github+json', FAPIURL], Output, [poNoConsole], swoHide);
    {$ENDIF}
    if not FOk then
      FError := 'no answer from GitHub';
  end;

  if FOk then
  begin
    Data := nil;
    try
      try
        Data := GetJSON(Output);
      except
        Data := nil;
      end;
      if (Data is TJSONObject) then
        ReadRelease(TJSONObject(Data))
      else if (Data is TJSONArray) then
      begin
        // Release list: the highest version wins
        Arr := TJSONArray(Data);
        Best := -1;
        for i := 0 to Arr.Count - 1 do
          if (Arr[i] is TJSONObject) and ((Best < 0) or
            (CompareVersions(TJSONObject(Arr[i]).Get('tag_name', ''),
                             TJSONObject(Arr[Best]).Get('tag_name', '')) > 0)) then
            Best := i;
        if (Best >= 0) then
          ReadRelease(TJSONObject(Arr[Best]));
      end;
    finally
      Data.Free;
    end;
    FOk := (FVersion <> '');
    if not FOk then
      FError := 'unexpected answer from GitHub';
  end;

  Synchronize(@Done);
end;

procedure TSciUpdateThread.Done;
begin
  // The component may be gone by now
  if Assigned(FUpdater) then
    FUpdater.ThreadDone(Self);
end;

{ TSciUpdater }

constructor TSciUpdater.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FIniSection := DefaultSection;
  FCheckAtStartup := True;
  FCheckInterval := 24;
  FIncludePrereleases := False;
end;

destructor TSciUpdater.Destroy;
begin
  Application.RemoveAsyncCalls(Self);
  // A check still running drops its result
  if Assigned(FThread) then
    FThread.FUpdater := nil;
  FThread := nil;
  inherited Destroy;
end;

procedure TSciUpdater.Loaded;
begin
  inherited Loaded;
  if (csDesigning in ComponentState) then Exit;
  if (FIniFileName <> '') then
    LoadSettings;
  // The first check waits until the application is running
  Application.QueueAsyncCall(@StartupCheck, 0);
end;

function TSciUpdater.IsIniSectionStored: Boolean;
begin
  Result := (FIniSection <> DefaultSection);
end;

function TSciUpdater.CanStore: Boolean;
begin
  Result := (FIniFileName <> '') and
    ([csDesigning, csLoading] * ComponentState = []);
end;

procedure TSciUpdater.LoadSettings;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(FIniFileName);
  try
    FCheckAtStartup := Ini.ReadBool(FIniSection, KeyCheckAtStartup, FCheckAtStartup);
    FSkippedVersion := Ini.ReadString(FIniSection, KeySkipVersion, FSkippedVersion);
  finally
    Ini.Free;
  end;
end;

procedure TSciUpdater.WriteValue(const Key, Value: String);
var
  Ini: TIniFile;
begin
  if not CanStore then Exit;
  Ini := TIniFile.Create(FIniFileName);
  try
    Ini.WriteString(FIniSection, Key, Value);
  finally
    Ini.Free;
  end;
end;

procedure TSciUpdater.SetIniFileName(const Value: String);
begin
  if (Value = FIniFileName) then Exit;
  FIniFileName := Value;
  // Set at run time, the stored settings are read at once
  if CanStore then
    LoadSettings;
end;

procedure TSciUpdater.SetCheckAtStartup(Value: Boolean);
begin
  if (Value = FCheckAtStartup) then Exit;
  FCheckAtStartup := Value;
  WriteValue(KeyCheckAtStartup, BoolToStr(Value, '1', '0'));
end;

procedure TSciUpdater.SetSkippedVersion(const Value: String);
begin
  if (Value = FSkippedVersion) then Exit;
  FSkippedVersion := Value;
  WriteValue(KeySkipVersion, Value);
end;

function TSciUpdater.GetCurrentVersion: String;
var
  Info: TFileVersionInfo;
begin
  if (FVersion <> '') then
    Exit(FVersion);
  // FileVersion carries the four numbers of the project options
  if (FFileVersion = '') then
  begin
    Info := TFileVersionInfo.Create(nil);
    try
      try
        Info.ReadFileInfo;
        FFileVersion := Info.VersionStrings.Values['FileVersion'];
      except
        FFileVersion := '';
      end;
    finally
      Info.Free;
    end;
  end;
  Result := FFileVersion;
end;

function TSciUpdater.GetChecking: Boolean;
begin
  Result := Assigned(FThread);
end;

function TSciUpdater.ReleasesPage: String;
begin
  Result := 'https://github.com/' + FRepoOwner + '/' + FRepository + '/releases';
end;

procedure TSciUpdater.StartupCheck(Data: PtrInt);
var
  Ini: TIniFile;
  Last: TDateTime;
begin
  if not FCheckAtStartup then Exit;
  // At most once per interval when the settings are stored
  Last := 0;
  if (FIniFileName <> '') then
  begin
    Ini := TIniFile.Create(FIniFileName);
    try
      Last := Ini.ReadFloat(FIniSection, KeyLastCheck, 0);
    finally
      Ini.Free;
    end;
  end;
  if ((Now - Last)*24 >= FCheckInterval) then
    CheckNow(False);
end;

procedure TSciUpdater.CheckNow(Manual: Boolean);
var
  URL: String;
begin
  if Assigned(FThread) or (FRepoOwner = '') or (FRepository = '') then Exit;
  URL := 'https://api.github.com/repos/' + FRepoOwner + '/' + FRepository + '/releases';
  if FIncludePrereleases then
    URL := URL + '?per_page=20'
  else
    URL := URL + '/latest';
  FThread := TSciUpdateThread.Create(Self, URL, FIncludePrereleases, Manual);
end;

procedure TSciUpdater.ThreadDone(T: TSciUpdateThread);
var
  Status: TSciUpdateStatus;
  Prefix: String;
  Ini: TIniFile;
begin
  FThread := nil;
  FErrorText := T.FError;
  if not T.FOk then
    Status := usFailed
  else
  begin
    FLatestVersion := T.FVersion;
    FReleaseNotes := T.FNotes;
    // Only pages of the repository are offered
    Prefix := 'https://github.com/' + FRepoOwner + '/' + FRepository + '/';
    if SameText(Copy(T.FURL, 1, Length(Prefix)), Prefix) then
      FReleaseURL := T.FURL
    else
      FReleaseURL := ReleasesPage;
    if (CompareVersions(FLatestVersion, CurrentVersion) > 0) and
       (T.FManual or not SameText(FLatestVersion, FSkippedVersion)) then
      Status := usNewVersion
    else
      Status := usUpToDate;
    if (FIniFileName <> '') then
    begin
      Ini := TIniFile.Create(FIniFileName);
      try
        Ini.WriteFloat(FIniSection, KeyLastCheck, Now);
      finally
        Ini.Free;
      end;
    end;
  end;
  if Assigned(FOnCheckDone) then
    FOnCheckDone(Self, Status, T.FManual);
end;

end.
