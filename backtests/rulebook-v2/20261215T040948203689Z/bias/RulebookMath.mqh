// Shared deterministic rules, exercised by RulebookChecks.mq5 in the tester.
int RuleNYMinute(datetime server,int shift)
{ MqlDateTime d; TimeToStruct(server+shift*3600,d); return d.hour*60+d.min; }
bool RuleRangeComplete(int minute,int end,int count,int hours,bool first,bool contiguous)
{ return minute>=end*60 && count==hours*12 && first && contiguous; }
bool RuleOpenExcluded(int minute) { return minute>=570 && minute<635; }
int RuleBias(double close,double ema,double previous)
{ if(close>ema && ema>previous) return 1; if(close<ema && ema<previous) return -1; return 0; }
bool RuleNextM5(datetime bar,datetime setup) { return bar==setup+300; }
bool RuleConfirmationAge(int age,int maximum) { return age>=1 && age<=maximum; }
double RuleVolume(double minimum,double maximum,double step,double minimumLoss,double budget)
{
 if(minimum<=0 || maximum<minimum || step<=0 || minimumLoss<=0 || budget<=0 || minimumLoss>budget+1e-8) return 0;
 double volume=NormalizeDouble(MathMin(maximum,MathFloor((budget/minimumLoss*minimum)/step+1e-9)*step),8);
 return volume>=minimum ? volume : 0;
}
bool RuleRewardRisk(bool buy,double entry,double stop,double target,double minimum)
{
 double risk=buy ? entry-stop : stop-entry;
 double reward=buy ? target-entry : entry-target;
 return risk>0 && reward>0 && reward/risk>=minimum;
}
double RuleAlign(double price,double tick,int digits,bool upward)
{
 if(tick<=0) return 0;
 return NormalizeDouble((upward ? MathCeil(price/tick-1e-9) : MathFloor(price/tick+1e-9))*tick,digits);
}
