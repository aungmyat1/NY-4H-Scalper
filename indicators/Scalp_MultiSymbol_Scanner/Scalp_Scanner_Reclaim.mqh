#ifndef SCALP_SCANNER_RECLAIM_MQH
#define SCALP_SCANNER_RECLAIM_MQH
// Pure transition kernel. pending +1 = upper sweep (SELL on reclaim), -1 = lower.
struct ReclaimState
  {
   int pending;
   int barsSince;
   int cooldown;
   double extreme;
   double signalExtreme;
  };
void ResetReclaim(ReclaimState &s)
  {
   s.pending=0; s.barsSince=0; s.cooldown=0; s.extreme=0; s.signalExtreme=0;
  }
int StepReclaim(ReclaimState &s, const double high, const double low, const double close,
                const double rh, const double rl, const int maxBars, const bool wick)
  {
   s.signalExtreme=0;
   // Two-sided bars are ambiguous even when close-based arming is selected.
   if(high>rh && low<rl) { ResetReclaim(s); return 0; }
   if(s.cooldown!=0)
     {
      if(close>rl && close<rh) ResetReclaim(s);
      return 0;
     }
   if(s.pending!=0)
     {
      s.barsSince++;
      if(s.barsSince>maxBars)
        {
         int expired=s.pending;
         ResetReclaim(s);
         if(!(close>rl && close<rh)) s.cooldown=expired;
         return 0;
        }
      if(s.pending==1 && high>s.extreme) s.extreme=high;
      if(s.pending==-1 && low<s.extreme) s.extreme=low;
      if(close>rl && close<rh)
        {
         int direction=-s.pending;
         double saved=s.extreme;
         ResetReclaim(s); s.signalExtreme=saved;
         return direction;
        }
      // Repeated sweeps preserve both age and the worst excursion.
      return 0;
     }
   bool swHi=wick ? high>rh : close>rh;
   bool swLo=wick ? low<rl : close<rl;
   if(swHi==swLo) return 0;
   s.pending=swHi ? 1 : -1;
   s.extreme=swHi ? high : low;
   s.barsSince=0;
   // Wick mode permits sweep-and-reclaim on the same closed candle.
   if(wick && close>rl && close<rh)
     {
      int direction=-s.pending;
      double saved=s.extreme;
      ResetReclaim(s); s.signalExtreme=saved;
      return direction;
     }
   return 0;
  }
#endif
