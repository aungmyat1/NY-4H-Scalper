#property strict
#property version "1.00"
#include "FillSessionMath.mqh"
int checks=0,failures=0;
void Check(bool ok,string name) { checks++; if(!ok) { failures++; Print("SESSION_CHECK_FAILED ",name); } }
int OnInit()
{
 if(!MQLInfoInteger(MQL_TESTER)) return INIT_FAILED;
 Check(FillNYMinute(D'2026.11.30 11:00',-7)==240,"04NY at11broker");
 Check(FillNYMinute(D'2026.11.30 23:00',-7)==960,"16NY at23broker");
 Check(!FillEntryClock(D'2026.11.30 10:59',-7,4,16),"before04 blocked");
 Check(FillEntryClock(D'2026.11.30 11:00',-7,4,16),"04 included");
 Check(FillEntryClock(D'2026.11.30 22:59',-7,4,16),"15:59 included");
 Check(!FillEntryClock(D'2026.11.30 23:00',-7,4,16),"16 excluded");
 Check(FillNYDayStart(D'2026.11.30 07:00',-7)==D'2026.11.30 07:00',"NYmidnight reset");
 Check(FillNYDayStart(D'2026.11.30 06:59',-7)==D'2026.11.29 07:00',"priorNYday beforemidnight");
 PrintFormat("FILL_SESSION_CHECKS checks=%d failures=%d",checks,failures);
 return failures==0 ? INIT_SUCCEEDED : INIT_FAILED;
}
void OnTick() {} // No trading calls.
