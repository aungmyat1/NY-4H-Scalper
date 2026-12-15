#property version "1.00"
#property strict
#include "RulebookMath.mqh"
int failures=0,checks=0;
void Check(bool passed,string name) { checks++; if(!passed) { failures++; Print("CHECK_FAILED ",name); } }
int OnInit()
{
 if(!MQLInfoInteger(MQL_TESTER)) return INIT_FAILED;
 Check(RuleNYMinute(D'2026.12.11 19:00',-7)==720,"broker19 equals NYnoon");
 Check(RuleNYMinute(D'2026.12.11 15:00',-7)==480,"broker15 equals NY08");
 Check(!RuleRangeComplete(719,12,48,4,true,true),"no pre-noon range lock");
 Check(RuleRangeComplete(720,12,48,4,true,true),"lock at noon");
 Check(!RuleRangeComplete(720,12,47,4,true,true),"missing bar rejected");
 Check(!RuleRangeComplete(720,12,48,4,false,true),"missing start rejected");
 Check(!RuleRangeComplete(720,12,48,4,true,false),"gapped range rejected");
 Check(!RuleOpenExcluded(569),"09:29 eligible");
 Check(RuleOpenExcluded(570),"09:30 excluded");
 Check(RuleOpenExcluded(634),"10:34 excluded");
 Check(!RuleOpenExcluded(635),"10:35 eligible");
 Check(RuleBias(110,100,99)==1,"bull bias");
 Check(RuleBias(90,100,101)==-1,"bear bias");
 Check(RuleBias(110,100,100)==0,"flat bias excluded");
 Check(RuleBias(110,100,101)==0,"conflicting slope excluded");
 Check(RuleNextM5(900,600),"next-bar followthrough");
 Check(!RuleNextM5(1200,600),"stale followthrough excluded");
 Check(RuleConfirmationAge(3,3),"third confirmation allowed");
 Check(!RuleConfirmationAge(4,3),"fourth confirmation expired");
 Check(RuleVolume(0.01,100,0.01,0.5,0.25)==0,"minimum-risk overshoot rejected");
 Check(MathAbs(RuleVolume(0.01,100,0.01,0.5,0.5)-0.01)<1e-8,"exact minimum accepted");
 Check(MathAbs(RuleVolume(0.01,100,0.01,0.5,0.9)-0.01)<1e-8,"volume floors down");
 Check(MathAbs(RuleVolume(0.01,100,0.01,0.5,1)-0.02)<1e-8,"budget volume");
 Check(RuleRewardRisk(true,100,90,120,2),"buy 2R");
 Check(!RuleRewardRisk(true,100,90,110,1.5),"insufficient reward rejected");
 Check(RuleRewardRisk(false,100,110,80,2),"sell 2R");
 Check(!RuleRewardRisk(false,100,90,80,2),"wrong-side stop rejected");
 Check(MathAbs(RuleAlign(100.13,0.25,2,false)-100.0)<1e-8,"round down tick");
 Check(MathAbs(RuleAlign(100.13,0.25,2,true)-100.25)<1e-8,"round up tick");
 PrintFormat("RULEBOOK_CHECKS checks=%d failures=%d",checks,failures);
 return failures==0 ? INIT_SUCCEEDED : INIT_FAILED;
}
void OnTick() {} // No trading, no files, no account mutation.
