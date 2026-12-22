param()
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$kernel=Get-Content -Raw -LiteralPath (Join-Path $root 'indicators/Scalp_Scanner_Reclaim.mqh')
# Compile actual pure MQL source with mechanical C# syntax adaptation.
$kernel=$kernel -replace '(?m)^#.*$',''
$kernel=$kernel -replace 'struct ReclaimState','public struct ReclaimState'
$kernel=$kernel -replace '(?m)^(\s+)(int|double) (pending|barsSince|cooldown|extreme|signalExtreme);','$1public $2 $3;'
$kernel=$kernel -replace 'void ResetReclaim\(ReclaimState &s\)','public static void ResetReclaim(ref ReclaimState s)'
$kernel=$kernel -replace 'int StepReclaim\(ReclaimState &s,','public static int StepReclaim(ref ReclaimState s,'
$kernel=$kernel -replace 'const (double|int|bool) ','$1 '
$kernel=$kernel -replace 'ResetReclaim\(s\)','ResetReclaim(ref s)'
$tests=@'
public static int Run() {
 int count=0;
 ReclaimState s=new ReclaimState();
 ResetReclaim(ref s);
 Check(StepReclaim(ref s,112,95,108,100,90,3,false)==0,"arm upper"); count++;
 Check(StepReclaim(ref s,109,96,106,100,90,3,false)==0 && s.extreme==112 && s.barsSince==1,"preserve worst upper sweep and age"); count++;
 Check(StepReclaim(ref s,108,95,98,100,90,3,false)==-1 && s.signalExtreme==112 && s.pending==0,"sell with original worst stop"); count++;
 Check(StepReclaim(ref s,99,94,96,100,90,3,false)==0,"consumed reclaim does not duplicate"); count++;
 ResetReclaim(ref s);
 StepReclaim(ref s,95,85,88,100,90,3,false);
 StepReclaim(ref s,96,87,89,100,90,3,false);
 Check(StepReclaim(ref s,97,86,94,100,90,3,false)==1 && s.signalExtreme==85,"lower sweep symmetry"); count++;
 ResetReclaim(ref s);
 StepReclaim(ref s,110,94,105,100,90,1,false);
 StepReclaim(ref s,111,94,106,100,90,1,false);
 Check(StepReclaim(ref s,112,94,98,100,90,1,false)==0 && s.pending==0,"repeated sweeps cannot extend deadline"); count++;
 ResetReclaim(ref s);
 StepReclaim(ref s,110,94,105,100,90,3,false);
 Check(StepReclaim(ref s,112,88,95,100,90,3,false)==0 && s.pending==0,"two-sided bar cancels pending"); count++;
 Check(StepReclaim(ref s,105,95,98,100,90,3,true)==-1 && s.signalExtreme==105,"wick same-bar reclaim"); count++;
 Check(StepReclaim(ref s,105,95,98,100,90,3,false)==0 && s.pending==0,"close mode ignores wick-only sweep"); count++;
 Check(StepReclaim(ref s,99,85,94,100,90,3,true)==1 && s.signalExtreme==85,"wick buy symmetry"); count++;
 ResetReclaim(ref s);
 StepReclaim(ref s,110,94,105,100,90,2,false);
 Check(StepReclaim(ref s,101,94,100,100,90,2,false)==0,"boundary equality is not inside"); count++;
 Check(StepReclaim(ref s,102,94,98,100,90,2,false)==-1,"last allowed reclaim bar"); count++;
 ResetReclaim(ref s);
 StepReclaim(ref s,110,94,105,100,90,1,false);
 StepReclaim(ref s,111,94,106,100,90,1,false);
 StepReclaim(ref s,112,94,107,100,90,1,false);
 Check(StepReclaim(ref s,113,94,108,100,90,1,false)==0 && s.pending==0 && s.cooldown==1,"expired excursion cannot rearm while outside"); count++;
 Check(StepReclaim(ref s,99,94,98,100,90,1,false)==0 && s.cooldown==0,"expired excursion must reset inside without a signal"); count++;
 return count;
}
static void Check(bool ok,string label) { if(!ok) throw new System.Exception(label); }
'@
Add-Type -TypeDefinition ('public static class ScannerKernel {'+$kernel+$tests+'}')
$count=[ScannerKernel]::Run()
Write-Output "PASS: $count reclaim transition regression cases (actual shared MQL kernel)."

# H4 v1.00 has different rules from scanner NY4H: test its actual adapter kernel separately.
$adapter=Get-Content -Raw -LiteralPath (Join-Path $root 'ea/families_v1/H4RangeReclaim_v1_00_SignalBus.mq5')
$h4=[regex]::Match($adapter,'(?s)// H4_KERNEL_BEGIN.*?\r?\n(.*?)// H4_KERNEL_END').Groups[1].Value
if(!$h4) { throw 'Missing H4 adapter test kernel' }
$h4=$h4 -replace 'struct H4BusState','public struct H4BusState'
$h4=$h4 -replace '(?m)^(\s+)(int|double) (direction|extreme|signalExtreme);','$1public $2 $3;'
$h4=$h4 -replace '(void|int|double|bool) (ResetH4|StepH4|H4Round|H4Prices|H4Score)\(','public static $1 $2('
$h4=$h4 -replace 'H4BusState &s','ref H4BusState s'
$h4=$h4 -replace 'double &(entry|sl|tp)','ref double $1'
$h4=$h4 -replace 'const (double|int|bool) ','$1 '
$h4=$h4 -replace 'ResetH4\(s\)','ResetH4(ref s)'
$h4=$h4 -replace 'MathMax\(','System.Math.Max('
$h4=$h4 -replace 'MathMin\(','System.Math.Min('
$h4=$h4 -replace 'MathCeil\(','System.Math.Ceiling('
$h4=$h4 -replace 'MathFloor\(','System.Math.Floor('
$h4=$h4 -replace 'MathRound\(','System.Math.Round('
$h4tests=@'
static double NormalizeDouble(double value,int digits) { return System.Math.Round(value,digits,System.MidpointRounding.AwayFromZero); }
public static int Run() {
 int count=0; H4BusState s=new H4BusState(); ResetH4(ref s);
 Check(StepH4(ref s,105,95,98,100,90)==-1 && s.signalExtreme==105,"same-bar sell"); count++;
 Check(StepH4(ref s,98,85,94,100,90)==1 && s.signalExtreme==85,"same-bar buy"); count++;
 Check(StepH4(ref s,105,85,94,100,90)==0 && s.direction==0,"both-sided cancellation"); count++;
 StepH4(ref s,110,95,107,100,90);
 StepH4(ref s,108,95,106,100,90);
 Check(StepH4(ref s,107,95,98,100,90)==-1 && s.signalExtreme==110,"upper extreme preserved"); count++;
 StepH4(ref s,95,80,85,100,90);
 StepH4(ref s,95,82,86,100,90);
 Check(StepH4(ref s,96,84,95,100,90)==1 && s.signalExtreme==80,"lower extreme preserved"); count++;
 StepH4(ref s,110,95,107,100,90);
 for(int i=0;i<20;i++) StepH4(ref s,108,95,105,100,90);
 Check(StepH4(ref s,99,95,98,100,90)==-1,"v100 has no 12-bar expiry"); count++;
 StepH4(ref s,110,95,107,100,90);
 Check(StepH4(ref s,99,85,95,100,90)==1 && s.signalExtreme==85,"opposite excursion switches side"); count++;
 StepH4(ref s,105,95,104,100,90);
 Check(StepH4(ref s,100,95,100,100,90)==0 && s.direction==-1,"strict boundary equality"); count++;
 Check(StepH4(ref s,99,95,98,100,90)==-1,"boundary then interior"); count++;
 Check(StepH4(ref s,99,95,98,100,90)==0,"consumed setup no duplicate"); count++;
 double entry=0,sl=0,tp=0;
 Check(H4Prices(1,90,10,100,101,0.25,0.3,2,ref entry,ref sl,ref tp) && entry==101 && sl==86 && tp==131,"buy spread-buffered structural 2R"); count++;
 Check(H4Prices(-1,110,10,100,101,0.25,0.3,2,ref entry,ref sl,ref tp) && entry==100 && sl==114 && tp==72,"sell spread-buffered structural 2R"); count++;
 Check(H4Prices(1,90,0.01,100,100,0.25,0,2,ref entry,ref sl,ref tp) && sl==89.75,"minimum one-tick buffer"); count++;
 Check(!H4Prices(1,120,10,100,101,0.25,0.3,2,ref entry,ref sl,ref tp),"wrong-side levels rejected"); count++;
 Check(!H4Prices(1,90,10,100,99,0.25,0.3,2,ref entry,ref sl,ref tp),"inverted quote rejected"); count++;
 Check(H4Score(0,10)==100 && H4Score(1.5,10)==70 && H4Score(3,10)==70,"scoring ranks without filtering"); count++;
 return count;
}
static void Check(bool ok,string label) { if(!ok) throw new System.Exception(label); }
'@
Add-Type -TypeDefinition ('public static class H4AdapterKernel {'+$h4+$h4tests+'}')
$h4count=[H4AdapterKernel]::Run()
Write-Output "PASS: $h4count H4 v1.00 transition/price/score regression cases (actual adapter kernel)."
# Prevent introducing a trading API or an execution include into this signal-only adapter.
if($adapter -match 'CTrade|OrderSend|OrderSendAsync|PositionModify|PositionClose|#include') {
  throw 'Signal-only adapter unexpectedly depends on an execution API or external include'
}
if($adapter -match 'input\s+\w+\s+Inp(MinScore|AllowedStatus)') { throw 'Producer contains consumer-only filters' }

$consumer=Get-Content -Raw -LiteralPath (Join-Path $root 'ea/Scalp_AutoEntry_100USD/Scalp_AutoEntry_100USD_EA.mq5')
$registry=[regex]::Match($consumer,'(?s)(bool RegistryNumber\(.*?)void PollProducerRegistry\(').Groups[1].Value
if(!$registry) { throw 'Missing actual registry validator' }
$registry=$registry -replace '\bdecimal\b','allowDecimal'
$registry=$registry -replace 'bool (RegistryNumber|ValidateProducerRegistry)\(','public static bool $1('
$registry=$registry -replace 'const (string|int|bool) ','$1 '
$registry=$registry -replace 'string tags\[\]; long offsets\[\];','string[] tags=new string[0]; long[] offsets=new long[0];'
$registry=$registry -replace 'string line=FileReadString\(handle\),v\[\];','string line=FileReadString(handle); string[] v;'
$registry=$registry -replace "StringSplit\(line,',',v\)","StringSplit(line,',',out v)"
$registry=$registry -replace 'ArraySize\(tags\)','tags.Length'
$registry=$registry -replace 'ArrayResize\((tags|offsets),count\+1\)','System.Array.Resize(ref $1,count+1)'
$registrytests=@'
const ulong InpMagicNumber=1144985;
const int SEEK_SET=0;
static string[] lines; static int index;
static string FileReadString(int h) { return lines[index++].TrimEnd('\r'); }
static bool FileIsEnding(int h) { return index>=lines.Length; }
static bool FileSeek(int h,int pos,int mode) { index=0; return true; }
static int StringLen(string s) { return s.Length; }
static ushort StringGetCharacter(string s,int i) { return s[i]; }
static int StringSplit(string s,char separator,out string[] values) { values=s.Split(separator); return values.Length; }
static long StringToInteger(string s) { long n; return long.TryParse(s,out n)?n:0; }
static double StringToDouble(string s) { return double.Parse(s,System.Globalization.CultureInfo.InvariantCulture); }
static bool MathIsValidNumber(double x) { return !double.IsNaN(x) && !double.IsInfinity(x); }
static bool Valid(string csv) { lines=csv.Split(new char[]{'\n'},System.StringSplitOptions.RemoveEmptyEntries); index=0; return ValidateProducerRegistry(1); }
static void Check(bool ok,string name) { if(!ok) throw new System.Exception(name); }
public static int Run() {
 string header="enabled,source_tag,file_pattern,symbols,allowed_strategies,min_score,producer_version,allowed_status,magic_offset,risk_pct_override,max_spread_sl_pct,shadow\n";
 string gold="1,GOLD,Signals_GOLD_*.csv,XAUUSD-VIP,TREND_PB;NY4H_RECL,70,v1.25,PRIME;GOOD,0,0.50,15,1\n";
 string btc="0,BTC_H4RCL,Signals_BTC_H4RCL_*.csv,BTCUSD,H4_RCL,70,v1.00,PRIME;GOOD,10000,0.25,15,1\n";
 Check(Valid(header+gold+btc),"valid disabled BTC and shadow GOLD");
 Check(!Valid(header+gold.Replace(",70,",",invalid,")),"invalid score");
 Check(!Valid(header+gold.Replace(",0.50,",",NaN,")),"invalid risk");
 Check(!Valid(header+btc.Replace(",10000,",",oops,")),"invalid offset cannot become base magic");
 Check(!Valid(header+gold.Replace(",15,1",",15,2")),"invalid shadow");
 Check(!Valid(header+gold.Replace("Signals_GOLD_", "Signals_OTHER_")),"source pattern mismatch");
 Check(!Valid(header+gold+btc.Replace(",10000,",",0,")),"duplicate later offset blocks entire registry");
 Check(!Valid(header+gold+gold),"duplicate source blocks entire registry");
 Check(!Valid("bad header\n"+gold),"invalid header");
 Check(!Valid(header+gold.Substring(1).Insert(0,"2")),"invalid enabled");
 Check(!Valid(header+gold.Replace(",15,1",",16,1")),"spread above 15");
 Check(!Valid(header+gold.Replace(",70,",",99999999999999999999999999,")),"oversized score token");
 return 12;
}
'@
Add-Type -TypeDefinition ('public static class BusRegistryValidator {'+$registry+$registrytests+'}')
$registryCount=[BusRegistryValidator]::Run()
Write-Output "PASS: $registryCount registry validation cases (actual consumer validation code)."

$gate=[regex]::Match($consumer,'(?s)(bool BusGateAllows\(.*?)bool RegistryNumber\(').Groups[1].Value
if(!$gate) { throw 'Missing actual gate reader' }
$gate=$gate -replace 'bool BusGateAllows\(','public static bool BusGateAllows('
$gate=$gate -replace 'const string ','string '
$gate=$gate -replace 'const datetime ','long '
$gate=$gate -replace '(GlobalVariableGet\([^,]+,)(first|last|flag)(\))','$1out $2$3'
$gatetests=@'
static System.Collections.Generic.Dictionary<string,double> values=new System.Collections.Generic.Dictionary<string,double>();
static bool changeDuringRead;
static bool GlobalVariableGet(string key,out double value) {
 bool found=values.TryGetValue(key,out value);
 if(changeDuringRead && key=="Gate_BTCUSD") values["Gate_BTCUSD_updated"]++;
 return found;
}
static bool MathIsValidNumber(double x) { return !double.IsNaN(x) && !double.IsInfinity(x); }
static void Check(bool ok,string label) { if(!ok) throw new System.Exception(label); }
public static int Run() {
 Check(!BusGateAllows("BTCUSD",1000),"missing gate");
 values["Gate_BTCUSD"]=1;
 Check(!BusGateAllows("BTCUSD",1000),"flag without explicit stamp fails closed");
 values["Gate_BTCUSD_updated"]=1000;
 Check(BusGateAllows("BTCUSD",1000),"fresh allow");
 Check(BusGateAllows("BTCUSD",1060),"60-second boundary");
 Check(!BusGateAllows("BTCUSD",1061),"read cannot refresh stale producer stamp");
 Check(!BusGateAllows("BTCUSD",994),"future stamp rejected");
 Check(BusGateAllows("BTCUSD",995),"five-second future tolerance");
 values["Gate_BTCUSD"]=0;
 Check(!BusGateAllows("BTCUSD",1000),"explicit veto");
 values["Gate_BTCUSD"]=1; values["Gate_BTCUSD_updated"]=double.NaN;
 Check(!BusGateAllows("BTCUSD",1000),"invalid stamp");
 values["Gate_BTCUSD_updated"]=1000; changeDuringRead=true;
 Check(!BusGateAllows("BTCUSD",1000),"changed snapshot rejected");
 return 10;
}
'@
Add-Type -TypeDefinition ('public static class BusGateReader {'+$gate+$gatetests+'}')
$gateCount=[BusGateReader]::Run()
Write-Output "PASS: $gateCount explicit gate timestamp cases (actual consumer gate code)."

$corePath=Join-Path $root 'ea/TradeMgmt_Core.mqh'
if(Test-Path -LiteralPath $corePath){
 $core=Get-Content -Raw -LiteralPath $corePath
 $body=[regex]::Match($core,'(?s)// TM_KERNEL_BEGIN.*?\r?\n(.*?)// TM_KERNEL_END').Groups[1].Value
 if(!$body){throw 'Missing shared production decision kernel'}
 $body=$body -replace '(double|bool) (TM\w+)\(','public static $1 $2('
 $body=$body -replace 'MathCeil\(','System.Math.Ceiling('
 $body=$body -replace 'MathFloor\(','System.Math.Floor('
 $body=$body -replace 'MathMax\(','System.Math.Max('
 $body=$body -replace 'MathMin\(','System.Math.Min('
 $tests=@'
static int checks=0;
const int ACCOUNT_TRADE_MODE_DEMO=0,ACCOUNT_TRADE_MODE_CONTEST=1,ACCOUNT_TRADE_MODE_REAL=2;
const int ACCOUNT_MARGIN_MODE_RETAIL_NETTING=0,ACCOUNT_MARGIN_MODE_EXCHANGE=1,ACCOUNT_MARGIN_MODE_RETAIL_HEDGING=2;
const int DEAL_TYPE_BUY=0,DEAL_TYPE_SELL=1;
static bool MathIsValidNumber(double value) { return !double.IsNaN(value) && !double.IsInfinity(value); }
static void Check(bool ok,string message) { checks++; if(!ok) throw new System.Exception(message); }
public static int Run() {
 checks=0;
 Check(TMCashRisk(10,0)==10,"account currency risk selected");
 Check(TMCashRisk(10,25)==25,"legacy SET alias preserves custom cash budget");
 Check(TMCashRisk(0,0)==0,"zero risk rejected");
 Check(TMCashRisk(-1,0)==0,"negative risk rejected");
 Check(TMCashRisk(10,-1)==0,"negative legacy risk rejected");
 Check(TMCashRisk(double.NaN,0)==0,"NaN account risk rejected");
 Check(TMCashRisk(10,double.PositiveInfinity)==0,"infinite legacy risk rejected");
 Check(TMManualAccountAllowed(0,42,0,2,false),"portable demo hedging wildcard login");
 Check(TMManualAccountAllowed(0,42,2,2,true),"portable real hedging wildcard login");
 Check(TMManualAccountAllowed(0,42,2,0,true),"portable real netting wildcard login");
 Check(TMManualAccountAllowed(0,42,2,1,true),"portable exchange accounting");
 Check(TMManualAccountAllowed(42,42,2,2,true),"optional matching login restriction");
 Check(!TMManualAccountAllowed(43,42,2,2,true),"optional mismatching login restriction");
 Check(!TMManualAccountAllowed(0,42,2,2,false),"real account opt-out");
 Check(TMManualAccountAllowed(0,42,1,2,false),"contest account supported");
 Check(!TMManualAccountAllowed(-1,42,0,2,true),"negative login rejected");
 Check(!TMManualAccountAllowed(0,0,0,2,true),"unavailable account rejected");
 Check(!TMManualAccountAllowed(0,42,3,2,true),"unknown trade mode rejected");
 Check(!TMManualAccountAllowed(0,42,0,3,true),"unknown margin mode rejected");
 Check(TMManualDealAllowed(0,0),"manual buy deal allowed");
 Check(TMManualDealAllowed(1,0),"manual sell deal allowed");
 Check(!TMManualDealAllowed(0,1144985),"EA buy deal blocks netting ownership");
 Check(!TMManualDealAllowed(1,1144985),"EA sell deal blocks netting ownership");
 Check(TMManualDealAllowed(2,1144985),"non-trading balance deal does not claim ownership");
 Check(TMOneR(1,100,90)==10,"buy original R");
 Check(TMOneR(-1,100,110)==10,"sell original R");
 Check(TMOneR(1,100,101)==0,"never reconstruct R from a profit stop");
 Check(TMOneR(0,100,90)==0,"invalid side");
 Check(!TMArmed(1,100,109.99,10),"pre-1R buy");
 Check(TMArmed(1,100,110,10),"at-1R buy");
 Check(TMArmed(-1,100,90,10),"at-1R sell");
 Check(!TMArmed(-1,100,90.01,10),"pre-1R sell");
 Check(System.Math.Abs(TMCandidate(1,100,110,1,15,0.5,0.1)-101)<0.000001,"BE buffer, not 1R profit lock");
 Check(System.Math.Abs(TMCandidate(-1,100,90,1,15,0.5,0.1)-99)<0.000001,"sell BE buffer");
 Check(TMCandidate(1,100,100.5,1,15,0.5,0.1)==0,"do not clip BE below entry for clearance");
 Check(TMCandidate(-1,100,99.5,1,15,0.5,0.1)==0,"sell clearance symmetry");
 Check(System.Math.Abs(TMCandidate(1,100,130,1,10,0.5,0.1)-120)<0.000001,"full-volume buy trail price");
 Check(System.Math.Abs(TMCandidate(-1,100,70,1,10,0.5,0.1)-80)<0.000001,"full-volume sell trail price");
 Check(TMTightens(1,101,102,0.1),"buy improvement");
 Check(!TMTightens(1,102,101,0.1),"never loosen buy");
 Check(TMTightens(-1,99,98,0.1),"sell improvement");
 Check(!TMTightens(-1,98,99,0.1),"never loosen sell");
 Check(!TMTightens(1,101,101.05,0.1),"minimum step");
 Check(TMStopSafe(1,101,110,111,0.5),"broker-safe buy SL");
 Check(!TMStopSafe(1,109.5,110,111,0.5),"strict broker clearance");
 Check(!TMStopSafe(-1,111.5,110,111,0.5),"strict sell clearance");
 Check(System.Math.Abs(TMRound(1,100.12,0.25,true)-100)<0.000001,"trail tick rounding");
 Check(System.Math.Abs(TMRound(-1,100.12,0.25,true)-100.25)<0.000001,"sell trail tick rounding");
 Check(System.Math.Abs(TMCostTarget(1,120,125)-125)<0.000001,"cost overlay extends buy backstop");
 Check(System.Math.Abs(TMCostTarget(1,120,110)-120)<0.000001,"cost overlay never tightens buy backstop");
 Check(System.Math.Abs(TMCostTarget(-1,80,75)-75)<0.000001,"cost overlay extends sell backstop");
 Check(System.Math.Abs(TMCostTarget(-1,80,85)-80)<0.000001,"cost overlay never tightens sell backstop");
 Check(System.Math.Abs(TMCostTarget(1,120,0)-120)<0.000001,"no cost target leaves plain R backstop");
 Check(TMCostTarget(0,120,125)==0,"invalid side cost target");
 Check(System.Math.Abs(TMSpreadOverlayPrice(1.0,0.1,1.0,1.0,1.5)-0.15)<0.000001,"spread overlay capped in cash");
 Check(System.Math.Abs(TMSpreadOverlayPrice(0.01,0.1,1.0,1.0,1.5)-0.01)<0.000001,"spread overlay below cap passes through");
 Check(TMSpreadOverlayPrice(1.0,0,1.0,1.0,1.5)==0,"spread overlay rejects invalid tick size");
 Check(TMSpreadOverlayPrice(1.0,0.1,1.0,0,1.5)==0,"spread overlay rejects zero volume");
 return checks;
}
'@
 Add-Type -TypeDefinition ('public static class SharedTradePolicy {'+$body+$tests+'}')
 $sharedCount=[SharedTradePolicy]::Run()
 Write-Output "PASS: $sharedCount shared TM100 production policy cases."
 if($core -match 'PositionClosePartial|\.Buy\(|\.Sell\(|OrderSend'){throw 'Shared manager contains an entry or partial-close API'}
 foreach($path in @('ea/Scalp_AutoEntry_100USD/Scalp_AutoEntry_100USD_EA.mq5','manual_trade_manager/ManualSLTP_1R_PlusCost_Trail_v2/ManualSLTP_1R_PlusCost_Trail_v2.mq5')){
  $wrapper=Get-Content -Raw -LiteralPath (Join-Path $root $path)
  if($wrapper -match 'PositionModify\(|PositionClosePartial\('){throw "Wrapper duplicates management execution: $path"}
  if($wrapper -notmatch '\.ProcessScope\('){throw "Wrapper does not delegate to the shared core: $path"}
 }
}

# Signal indicators: exercise actual production filters and the daily-cache routine.
$ssp=Get-Content -Raw -LiteralPath (Join-Path $root 'indicators/current running indicator/SuperScalp_Pro_Mode1_Signals/SuperScalp_Pro_Mode1_Signals.mq5')
$room=Get-Content -Raw -LiteralPath (Join-Path $root 'indicators/current running indicator/Scalp_1R_Room_Check/Scalp_1R_Room_Check.mq5')
$sspKernel=[regex]::Match($ssp,'(?s)// SSP_KERNEL_BEGIN.*?\n(.*?)// SSP_KERNEL_END').Groups[1].Value
$roomKernel=[regex]::Match($room,'(?s)// RRC_KERNEL_BEGIN.*?\n(.*?)// RRC_KERNEL_END').Groups[1].Value
$daily=[regex]::Match($room,'(?s)void UpdateDailyGate\(\).*?(?=//\+---)').Value
if(!$sspKernel -or !$roomKernel -or !$daily){throw 'Missing production signal gate source'}
$body=$sspKernel+$roomKernel+$daily
$body=$body -replace '(?m)^(bool|int|void) ','static $1 '
$body=$body -replace '\bdatetime\b','long'
$body=$body -replace 'MqlRates d1\[\];','MqlRates[] d1=new MqlRates[1];'
$body=$body -replace 'double buf\[\];','double[] buf=new double[1];'
$tests=@'
const double EMPTY_VALUE=double.MaxValue;
const int INVALID_HANDLE=-1, PERIOD_D1=16408;
const string _Symbol="FIXTURE";
static bool Daily_Gate_Enabled=true,Log_Daily_Gate=false;
static double Min_Daily_Range_ATR_Mult=0.6,g_prevD1Range,g_d1Atr;
static int g_hAtrD1=1;
static bool g_gateReady,g_dailyRangeOk;
static long g_gateCachedD1,g_deadZoneLogged;
static bool fixtureRates=true,fixtureAtr=true;
static double fixtureAtrValue=20;
static MqlRates fixtureDay=new MqlRates{time=100,high=110,low=100};
struct MqlRates { public long time; public double high,low; }
static void ArraySetAsSeries(MqlRates[] a,bool b) {}
static int CopyRates(string symbol,int tf,int shift,int count,MqlRates[] a) { a[0]=fixtureDay; return fixtureRates?1:0; }
static int CopyBuffer(int handle,int b,int shift,int count,double[] a) { a[0]=fixtureAtrValue; return fixtureAtr?1:0; }
static void PrintFormat(string format,params object[] args) {}
static double MathAbs(double value) { return System.Math.Abs(value); }
static bool MathIsValidNumber(double value) { return !double.IsNaN(value) && !double.IsInfinity(value); }
static int count;
static void Check(bool ok,string name) { count++; if(!ok)throw new System.Exception(name); }
public static int Run() {
 Check(SSPClosedShift(0,100,60,159)==1,"forming HTF excluded");
 Check(SSPClosedShift(0,100,60,160)==0,"completed HTF included at close");
 Check(SSPClosedShift(-1,100,60,160)==-1,"missing HTF rejected");
 Check(SSPClosedShift(0,100,60,99)==-1,"future HTF rejected");
 Check(SSPHtfPass(1,110,100,2,5),"buy HTF distance boundary");
 Check(SSPHtfPass(-1,90,100,2,5),"sell HTF distance boundary");
 Check(!SSPHtfPass(1,109,100,2,5),"near HTF filtered");
 Check(!SSPHtfPass(1,90,100,2,0),"wrong trend blocked");
 Check(!SSPHtfPass(1,110,EMPTY_VALUE,2,0),"missing HTF cannot fail open");
 Check(!SSPHtfPass(1,110,100,0,0),"zero ATR rejected");
 Check(!SSPValue(double.NaN),"NaN rejected");
 Check(!SSPValue(EMPTY_VALUE),"empty indicator rejected");
 Check(RRCFreshQuote(100,101,100,110,10),"quote-age boundary");
 Check(!RRCFreshQuote(100,101,99,110,10),"stale quote blocked");
 Check(!RRCFreshQuote(100,101,116,110,10),"future quote blocked");
 Check(!RRCFreshQuote(101,100,110,110,10),"crossed quote blocked");
 Check(!RRCPositive(EMPTY_VALUE),"room ATR empty rejected");
 Check(!RRCDailyPass(110,100,EMPTY_VALUE,0.6),"daily empty ATR blocks");
 Check(!RRCDailyPass(99,100,20,0.6),"invalid D1 range blocks");
 fixtureAtr=false; UpdateDailyGate();
 Check(!g_gateReady && !g_dailyRangeOk && g_gateCachedD1==0,"ATR failure neither opens nor caches day");
 fixtureAtr=true; UpdateDailyGate();
 Check(g_gateReady && !g_dailyRangeOk && g_gateCachedD1==100,"same-day ATR recovery evaluates blocked range");
 UpdateDailyGate();
 Check(g_gateReady && !g_dailyRangeOk,"cached blocked day remains blocked");
 fixtureDay.time=200; fixtureDay.high=120; fixtureAtr=false; UpdateDailyGate();
 Check(!g_gateReady && !g_dailyRangeOk && g_gateCachedD1==100,"new-day missing ATR cannot inherit prior result");
 fixtureAtr=true; UpdateDailyGate();
 Check(g_gateReady && g_dailyRangeOk && g_gateCachedD1==200,"new-day data recovery opens valid range");
 fixtureRates=false; UpdateDailyGate();
 Check(!g_gateReady && !g_dailyRangeOk,"history failure blocks");
 Daily_Gate_Enabled=false; UpdateDailyGate();
 Check(g_gateReady && g_dailyRangeOk,"explicitly disabled daily gate bypasses");
 return count;
}
'@
Add-Type -TypeDefinition ('public static class SignalIndicatorGates {'+$body+$tests+'}')
$count=[SignalIndicatorGates]::Run()
Write-Output "PASS: $count SuperScalp/Room Check production gate and daily-cache regression cases."
foreach($signalSource in @($ssp,$room,(Get-Content -Raw -LiteralPath (Join-Path $root 'indicators/Scalp_MultiSymbol_Scanner.mq5')))) {
 if($signalSource -match '\b(OrderSend|OrderSendAsync|PositionModify|PositionClose|PositionClosePartial)\s*\('){throw 'Signal indicator contains order/position execution'}
}
if($ssp -notmatch 'iATR\(_Symbol, PERIOD_CURRENT, InpSupertrendPeriod\)' -or $ssp -notmatch 'InpSupertrendMult \* stAtr\[j\]'){throw 'Supertrend period not connected to its own ATR'}
if($ssp -notmatch 'ArraySetAsSeries\(time,false\)' -or $ssp -notmatch 'ArraySetAsSeries\(close,false\)'){throw 'SuperScalp depends on implicit price-array indexing'}
if($room -notmatch 'tf==PERIOD_CURRENT \? \(ENUM_TIMEFRAMES\)_Period : tf'){throw 'Room Check CSV may emit an unresolved CURRENT timeframe'}

# Exercise the production netting-history walk, including history/read failures.
$ownership=[regex]::Match($core,'(?s)   bool ManualOwnership\(ulong id\).*?(?=   bool Selected\()').Value
if(!$ownership){throw 'Missing production netting ownership guard'}
$ownership=$ownership -replace 'bool ManualOwnership','static bool ManualOwnership'
$ownership=$ownership -replace 'DEAL_TYPE,type\)','DEAL_TYPE,out type)'
$ownership=$ownership -replace 'DEAL_MAGIC,magic\)','DEAL_MAGIC,out magic)'
$dealPolicy=[regex]::Match($core,'(?s)bool TMManualDealAllowed\(.*?\n  \{.*?\}').Value
$dealPolicy=$dealPolicy -replace '^bool ','static bool '
$ownershipTests=@'
const int ACCOUNT_MARGIN_MODE=1,ACCOUNT_MARGIN_MODE_RETAIL_HEDGING=2,DEAL_TYPE_BUY=0,DEAL_TYPE_SELL=1,DEAL_TYPE=0,DEAL_MAGIC=1;
struct Config { public bool manual_only; }
static Config m_cfg=new Config{manual_only=true};
static long margin=0;
static bool historyReady=true,readReady=true;
static long[] magics=new long[]{0,0};
static long AccountInfoInteger(int key) { return margin; }
static bool HistorySelectByPosition(ulong id) { return historyReady; }
static int HistoryDealsTotal() { return magics.Length; }
static ulong HistoryDealGetTicket(int index) { return (ulong)(index+1); }
static bool HistoryDealGetInteger(ulong ticket,int property,out long value) { value=property==DEAL_TYPE?DEAL_TYPE_BUY:magics[(int)ticket-1]; return readReady; }
static void Check(bool ok,string name) { if(!ok)throw new System.Exception(name); }
public static int Run() {
 Check(ManualOwnership(10),"all manual deals permit netting ownership");
 magics=new long[]{0,1144985}; Check(!ManualOwnership(10),"later EA deal blocks merged position");
 magics=new long[]{1144985,0}; Check(!ManualOwnership(10),"manual latest deal cannot conceal earlier EA ownership");
 magics=new long[0]; Check(!ManualOwnership(10),"empty history cannot establish ownership");
 magics=new long[]{0}; historyReady=false; Check(!ManualOwnership(10),"unavailable history pauses management");
 historyReady=true; readReady=false; Check(!ManualOwnership(10),"failed deal read pauses management");
 margin=2; Check(ManualOwnership(10),"hedging preserves per-ticket ownership policy");
 margin=0; m_cfg.manual_only=false; Check(ManualOwnership(10),"auto scope remains governed by auto ownership");
 m_cfg.manual_only=true; readReady=true; Check(ManualOwnership(10),"history recovery resumes eligible manual position");
 return 9;
}
'@
Add-Type -TypeDefinition ('public static class NettingOwnershipPolicy {'+$ownership+$dealPolicy+$ownershipTests+'}')
Write-Output ('PASS: '+[NettingOwnershipPolicy]::Run()+' production netting-history ownership cases.')

# Actual snapshot header; mechanical C# adaptation with fault-injected file APIs.
# These tests do not simulate MT5 history arrival or OS crash durability.
$snapshot=Get-Content -Raw -LiteralPath (Join-Path $root 'indicators/AI_SnapshotWriter.mqh')
$snapshot=$snapshot -replace '(?m)^#.*$',''
$snapshot=[regex]::Replace($snapshot,'(?s)struct AISnapshotData\s*\{(.*?)\};',{
 param($match)
 'public struct AISnapshotData {'+([regex]::Replace($match.Groups[1].Value,'(?m)^(\s+)(string|datetime|int|long|double) ','$1public $2 '))+'}'
})
$snapshot=$snapshot -replace '(?m)^(string|bool) (AI_\w+)\(','public static $1 $2('
$snapshot=$snapshot -replace '\bconst (string|double|AISnapshotData) ','$1 '
$snapshot=$snapshot -replace 'AISnapshotData &d','AISnapshotData d'
$snapshot=$snapshot -replace '\bdatetime\b','long'
$snapshotTests=@'
const double EMPTY_VALUE=double.MaxValue;
const int TIME_DATE=1,TIME_SECONDS=2,FILE_READ=1,FILE_WRITE=2,FILE_BIN=4,FILE_TXT=8,FILE_ANSI=16,CP_UTF8=65001,FILE_REWRITE=32;
static System.Collections.Generic.Dictionary<string,string> files=new System.Collections.Generic.Dictionary<string,string>();
class Handle { public string path; public bool write; }
static System.Collections.Generic.Dictionary<int,Handle> handles=new System.Collections.Generic.Dictionary<int,Handle>();
static int next=1,error=0; const int INVALID_HANDLE=-1; static string fault="";
static int StringLen(string s) { return s.Length; }
static ushort StringGetCharacter(string s,int i) { return s[i]; }
static string ShortToString(ushort c) { return ((char)c).ToString(); }
static string StringFormat(string format,int n) { return (format.StartsWith("\\u") ? "\\u" : "")+n.ToString("X4"); }
static string IntegerToString(long n) { return n.ToString(System.Globalization.CultureInfo.InvariantCulture); }
static string DoubleToString(double n,int digits) { return n.ToString("F"+digits,System.Globalization.CultureInfo.InvariantCulture); }
static string TimeToString(long n,int flags) { return new System.DateTime(1970,1,1).AddSeconds(n).ToString("yyyy.MM.dd HH:mm:ss"); }
static bool MathIsValidNumber(double n) { return !double.IsNaN(n) && !double.IsInfinity(n); }
static double MathMax(double a,double b) { return System.Math.Max(a,b); }
static double MathMin(double a,double b) { return System.Math.Min(a,b); }
static void ResetLastError() { error=0; }
static int GetLastError() { return error; }
static int FileOpen(string path,int flags,int delimiter=0,int cp=0) {
 bool writing=(flags&FILE_WRITE)!=0, temporary=path.EndsWith(".tmp");
 if((fault=="locked" && path.EndsWith(".lock")) || (fault=="open" && writing && temporary) || (fault=="read" && !writing && temporary)) { error=5; return -1; }
 if(writing && temporary) files[path]="";
 int id=next++; handles[id]=new Handle{path=path,write=writing}; return id;
}
static uint FileWriteString(int id,string text) {
 string value=fault=="short" ? text.Substring(0,text.Length/2) : text;
 files[handles[id].path]=value; return (uint)value.Length;
}
static void FileFlush(int id) { if(fault=="flush")error=5; }
static ulong FileSize(int id) { return (ulong)files[handles[id].path].Length; }
static void FileClose(int id) { if(fault=="close" && handles[id].write && handles[id].path.EndsWith(".tmp"))error=5; handles.Remove(id); }
static string FileReadString(int id) { return fault=="corrupt" ? "broken" : files[handles[id].path]; }
static bool FileMove(string source,int location,string target,int flags) { if(fault=="move") { error=5; return false; } files[target]=files[source]; files.Remove(source); return true; }
static void Check(bool ok,string message) { if(!ok)throw new System.Exception(message); }
static AISnapshotData Sample() {
 return new AISnapshotData{broker_symbol="EURUSD-VIP",scanner_name="scanner",bar_time_broker=9600,h1_bar_time_broker=3600,
 tick_time=9999,server_time=10000,gmt_time=2800,digits=5,max_tick_age_sec=120,spread_points=12,
 h1_close=1.2,h1_ema50=1.1,h1_bias="BULLISH",m5_open=1.1,m5_high=1.3,m5_low=1.0,m5_close=1.2,m5_atr14=0.02,
 verdict_tag="EVALUATED",notes="No executable trade"};
}
public static string JsonExample(bool known) {
 AISnapshotData d=Sample(); d.gmt_time=known?2800:0; d.scanner_name="A\"\\\n\t\u263a"; return AI_SnapshotJson(d);
}
public static int Run() {
 int count=0; AISnapshotData d=Sample();
 Check(AI_ValidSnapshot(d),"valid coherent snapshot"); count++;
 d.tick_time=10001; Check(!AI_ValidSnapshot(d),"future quote rejected"); count++;
 d=Sample(); d.tick_time=9800; Check(!AI_ValidSnapshot(d),"stale quote rejected"); count++;
 d=Sample(); d.m5_high=1.0; Check(!AI_ValidSnapshot(d),"invalid OHLC rejected"); count++;
 d=Sample(); d.h1_ema50=EMPTY_VALUE; Check(!AI_ValidSnapshot(d),"finite EMPTY_VALUE rejected"); count++;
 d=Sample(); d.m5_atr14=double.NaN; Check(!AI_ValidSnapshot(d),"NaN rejected"); count++;
 d=Sample(); d.h1_bar_time_broker=7200; Check(!AI_ValidSnapshot(d),"forming H1 rejected"); count++;
 d=Sample(); d.server_time=9800; Check(!AI_ValidSnapshot(d),"forming M5 rejected"); count++;
 string[] symbols={"EUR/USD","EUR_USD","EURUSD","eurusd","A\u0101","A\u0001","CON","a:b?*<>|\""};
 var paths=new System.Collections.Generic.HashSet<string>(System.StringComparer.OrdinalIgnoreCase);
 foreach(string sym in symbols) { string path=AI_BuildSnapshotPath("AI_Agent\\signals",sym); Check(path!="" && paths.Add(path),"symbol identity preserved "+sym); count++; }
 Check(AI_BuildSnapshotPath("..\\signals","EURUSD")=="" && AI_BuildSnapshotPath("C:\\signals","EURUSD")=="" && AI_BuildSnapshotPath("AI_Agent\\\\signals","EURUSD")=="","unsafe directories rejected"); count++;
 Check(AI_BuildSnapshotPath("AI_Agent\\signals",new string('a',41))=="","overlong names rejected without truncation"); count++;
 foreach(string failure in new[]{"locked","open","short","flush","close","read","corrupt","move"}) {
  d=Sample(); fault=failure; string path=AI_BuildSnapshotPath("AI_Agent\\signals",d.broker_symbol); files[path]="last-good";
  Check(!AI_WriteSymbolSnapshot("AI_Agent\\signals",d),"failure must return false: "+failure);
  Check(files[path]=="last-good" && handles.Count==0,"failure preserves last-good and releases handles: "+failure);
  fault=""; Check(AI_WriteSymbolSnapshot("AI_Agent\\signals",d),"retry succeeds: "+failure);
  Check(files[path]==AI_SnapshotJson(d) && handles.Count==0,"complete retry payload: "+failure); count++;
 }
 return count;
}
'@
Add-Type -TypeDefinition ('public static class AISnapshotKernel {'+$snapshot+$snapshotTests+'}')
$snapshotCount=[AISnapshotKernel]::Run()
$knownSnapshot=[AISnapshotKernel]::JsonExample($true) | ConvertFrom-Json
$unknownSnapshot=[AISnapshotKernel]::JsonExample($false) | ConvertFrom-Json
if($knownSnapshot.offset_status -ne 'estimated_current_diff' -or $knownSnapshot.offset_sec_est -ne 7200 -or $knownSnapshot.historical_offset_verified -ne $false) { throw 'Incorrect estimated UTC provenance' }
if($unknownSnapshot.offset_status -ne 'unknown_unavailable' -or $null -ne $unknownSnapshot.offset_sec_est -or $null -ne $unknownSnapshot.bar_time_utc -or $null -ne $unknownSnapshot.bar_time_mmt) { throw 'Unknown UTC fabricated as a value' }
if($knownSnapshot.scanner_name -ne "A`"\`n`t$([char]0x263a)") { throw 'JSON escaping round trip failed' }
Write-Output "PASS: $snapshotCount snapshot validation/publication fault cases + JSON round trips (actual header; simulated file APIs)."
