#property version "1.00"
#property strict
#include "NY4H_P12_Rules.mqh"
int checks=0,failures=0;
void Check(bool ok,string name) { checks++; if(!ok) { failures++; Print("P12_FAILED ",name); } }
int OnInit()
{
 if(!MQLInfoInteger(MQL_TESTER)) return INIT_FAILED;
 Check(P12RegimeAllowed(1,110,101,99,10,10,0.1,1.1),"uptrend allows buy");
 Check(!P12RegimeAllowed(-1,110,101,99,10,10,0.1,1.1),"uptrend blocks short");
 Check(P12RegimeAllowed(-1,90,99,101,10,10,0.1,1.1),"downtrend allows short");
 Check(!P12RegimeAllowed(1,90,99,101,10,10,0.1,1.1),"downtrend blocks buy");
 Check(P12RegimeAllowed(1,100,100,100,10,10,0.1,1.1),"flat stable range allows buy");
 Check(P12RegimeAllowed(-1,100,100,100,10,10,0.1,1.1),"flat stable range allows short");
 Check(!P12RegimeAllowed(1,100,100,100,12,10,0.1,1.1),"flat expanding volatility is ambiguous");
 Check(!P12RegimeAllowed(1,90,101,99,10,10,0.1,1.1),"opposed price and slope block");
 Check(!P12RegimeAllowed(1,110,101,99,0,10,0.1,1.1),"missing ATR blocks");
 Check(!P12RegimeAllowed(0,110,101,99,10,10,0.1,1.1),"invalid direction blocks");
 Check(!P12RegimeAllowed(1,100,EMPTY_VALUE,EMPTY_VALUE,10,10,0.1,1.1),"empty EMA is not a flat range");
 Check(MathAbs(P12SweepStop(1,100,10,2,0.3)-95)<1e-8,"long additive buffer");
 Check(MathAbs(P12SweepStop(-1,100,10,2,0.3)-105)<1e-8,"short additive buffer");
 Check(P12SweepStop(1,100,0,2,0.3)==0,"missing stop ATR blocks");
 Check(P12SweepStop(1,100,10,-2,0.3)==0,"invalid spread blocks");
 Check(P12SweepStop(1,100,EMPTY_VALUE,2,0.3)==0,"empty stop ATR blocks");
 PrintFormat("P12_CHECKS checks=%d failures=%d",checks,failures);
 return failures==0 ? INIT_SUCCEEDED : INIT_FAILED;
}
void OnTick() {} // No trading calls.
