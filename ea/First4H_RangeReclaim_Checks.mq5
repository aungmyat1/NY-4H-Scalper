#property strict
#property version "1.02"
#include "First4H_RangeReclaim_Core.mqh"
int checks=0,failures=0;
void Check(bool ok,string name){checks++;if(!ok){failures++;Print("F4H_CHECK_FAILED ",name);}}
int OnInit()
{
 if(!MQLInfoInteger(MQL_TESTER)) return INIT_FAILED;
 Check(F4H_StrictInside(105,100,110),"interior confirms");
 Check(!F4H_StrictInside(100,100,110),"lower equality rejects");
 Check(!F4H_StrictInside(110,100,110),"upper equality rejects");
 Check(!F4H_StrictInside(99,100,110),"opposite-boundary low rejects");
 Check(!F4H_StrictInside(111,100,110),"opposite-boundary high rejects");
 Check(!F4H_StrictInside(105,110,100),"inverted range rejects");
 Check(MathAbs(F4H_ProtectiveStop(1,100,0,.01,2)-99.99)<1e-8,"raw buy one tick below");
 Check(MathAbs(F4H_ProtectiveStop(-1,100,0,.01,2)-100.01)<1e-8,"raw sell one tick above");
 Check(MathAbs(F4H_ProtectiveStop(1,100.03,0,.05,2)-99.95)<1e-8,"buy outward alignment");
 Check(MathAbs(F4H_ProtectiveStop(-1,100.03,0,.05,2)-100.10)<1e-8,"sell outward alignment");
 Check(MathAbs(F4H_ProtectiveStop(1,100,.2,.01,2)-99.8)<1e-8,"larger optional buffer retained");
 Check(F4H_ProtectiveStop(1,100,0,0,2)==0,"missing tick rejects");
 Check(F4H_ProtectiveStop(0,100,0,.01,2)==0,"invalid direction rejects");
 Check(F4H_WickBreakDirection(111,103,110,100)==1 && F4H_StrictInside(105,100,110),"upper wick same-bar short confirmation");
 Check(F4H_WickBreakDirection(108,99,110,100)==-1 && F4H_StrictInside(105,100,110),"lower wick same-bar long confirmation");
 Check(F4H_WickBreakDirection(110,100,110,100)==0,"touch without penetration is not trigger");
 Check(F4H_WickBreakDirection(111,99,110,100)==2,"both-side OHLC ambiguity detected");
 PrintFormat("F4H102_CHECKS checks=%d failures=%d",checks,failures);
 return failures==0?INIT_SUCCEEDED:INIT_FAILED;
}
void OnTick(){} // Never opens, closes or modifies positions.
