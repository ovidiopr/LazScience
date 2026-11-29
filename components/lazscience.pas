{ This file was automatically created by Lazarus. Do not edit!
  This source is only used to compile and install the package.
 }

unit LazScience;

{$warn 5023 off : no warning about unused units}
interface

uses
  uSciEdit, uSciPID, uSciReader, uSciReaderDlg, uSciThermoCouple, uSciDM3, 
  uSciDM3Connector, uSciPeriodicTable, uSciPeriodicTableDlg, 
  uSciPeriodicTableReg, uSciRestorer, uSciUpdater, LazarusPackageIntf;

implementation

procedure Register;
begin
  RegisterUnit('uSciEdit', @uSciEdit.Register);
  RegisterUnit('uSciPID', @uSciPID.Register);
  RegisterUnit('uSciReader', @uSciReader.Register);
  RegisterUnit('uSciReaderDlg', @uSciReaderDlg.Register);
  RegisterUnit('uSciThermoCouple', @uSciThermoCouple.Register);
  RegisterUnit('uSciDM3', @uSciDM3.Register);
  RegisterUnit('uSciDM3Connector', @uSciDM3Connector.Register);
  RegisterUnit('uSciPeriodicTableReg', @uSciPeriodicTableReg.Register);
  RegisterUnit('uSciRestorer', @uSciRestorer.Register);
  RegisterUnit('uSciUpdater', @uSciUpdater.Register);
end;

initialization
  RegisterPackage('LazScience', @Register);
end.
