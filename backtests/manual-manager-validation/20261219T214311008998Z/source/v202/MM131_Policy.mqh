#ifndef MM131_POLICY_MQH
#define MM131_POLICY_MQH
// Pure decision functions for the v1.31 1R-gap runner trail. Kept free of terminal calls so the
// arithmetic can be mirrored by the offline harness MQL5/Files/Temp/MM131_Policy_Check.py.
// Only the v1.31-specific maths lives here; the generic helpers are re-declared with the MM131
// prefix so this header stays self-contained and cannot be broken by edits in another folder.
#ifdef __cplusplus
#include <cmath>
double MM131Floor(double x) { return std::floor(x); }
double MM131Ceil(double x) { return std::ceil(x); }
#else
double MM131Floor(double x) { return MathFloor(x); }
double MM131Ceil(double x) { return MathCeil(x); }
#endif

double MM131Max(double a,double b) { return a>b?a:b; }
double MM131Min(double a,double b) { return a<b?a:b; }
double MM131Abs(double x) { return x<0?-x:x; }

// A stop may only ever be improved, by at least minimum_step in the position's own favour.
bool MM131Tightens(int side,double candidate,double previous,double minimum_step)
{
   if(candidate<=0) return false;
   if(minimum_step<0) return false;
   return previous<=0 || (double)side*(candidate-previous)>=minimum_step;
}

// A stop must sit at least minimum_distance from the current executable quote on its own side.
bool MM131StopSafe(int side,double price,double quote,double minimum_distance)
{
   if(price<=0 || quote<=0 || minimum_distance<0) return false;
   return (double)side*(quote-price)+1e-9>=minimum_distance;
}

// Stage 0: the volatility distance used for the initial SL and therefore for the frozen R.
// A non-positive ATR multiple disables the volatility leg, leaving only the broker minimum.
double MM131StopDistance(double atr,double multiple,double minimum_distance)
{
   if(minimum_distance<0) return 0;
   double atr_leg=(atr>0 && multiple>0)?atr*multiple:0.0;
   return MM131Max(atr_leg,minimum_distance);
}

// Stages 2 and 3: the trail gap. The floor is 1R; an ATR multiple can only widen it, never
// narrow it below R, so the give-back from a peak is capped by the widest active measure.
double MM131Gap(double r_price,double atr,double atr_multiple,double minimum_distance)
{
   if(r_price<=0 || minimum_distance<0) return 0;
   double atr_leg=(atr>0 && atr_multiple>0)?atr*atr_multiple:0.0;
   return MM131Max(r_price,MM131Max(atr_leg,minimum_distance));
}

// Stop implied by the peak proxy (the live executable quote), tick-aligned away from the market.
double MM131TrailPrice(int side,double quote,double gap,double tick)
{
   if(side!=1 && side!=-1) return 0;
   if(quote<=0 || gap<=0 || tick<=0) return 0;
   double raw=quote-(double)side*gap;
   if(raw<=0) return 0;
   return (side==1?MM131Floor(raw/tick+1e-8):MM131Ceil(raw/tick-1e-8))*tick;
}

// Stage 1: the breakeven floor. Aligned away from entry, so the buffer can never place the floor
// at or inside the entry price.
double MM131BePrice(int side,double entry,double buffer,double tick)
{
   if(side!=1 && side!=-1) return 0;
   if(entry<=0 || tick<=0) return 0;
   if(buffer<0) buffer=0;
   double raw=entry+(double)side*buffer;
   return (side==1?MM131Ceil(raw/tick-1e-8):MM131Floor(raw/tick+1e-8))*tick;
}

// The more protective of the two legs; 0 means "that leg produced no candidate".
double MM131Candidate(int side,double be_floor,double trail)
{
   if(side!=1 && side!=-1) return 0;
   if(be_floor<=0 && trail<=0) return 0;
   if(be_floor<=0) return trail;
   if(trail<=0) return be_floor;
   return side==1?MM131Max(be_floor,trail):MM131Min(be_floor,trail);
}

// A stage is reached on the executable price, measured in the frozen original R.
bool MM131Armed(double favorable,double r_price,double trigger_r)
{
   if(r_price<=0 || trigger_r<=0) return false;
   return favorable+1e-9>=r_price*trigger_r;
}

// The spread is compared with the R price distance, so the guard is lot-independent.
bool MM131SpreadOk(double spread,double r_price,double max_pct)
{
   if(r_price<=0 || max_pct<=0) return true;
   if(spread<0) return false;
   return 100.0*spread/r_price<=max_pct+1e-9;
}

// Advisory only: this manager never resizes a position. A cap of 0 or less disables the check.
bool MM131RiskWithinCap(double cash_r,double equity,double cap_pct)
{
   if(equity<=0 || cap_pct<=0) return true;
   return 100.0*cash_r/equity<=cap_pct+1e-9;
}

#ifndef __cplusplus
// One manager per account. A free lock or our own token is claimable; another chart's token is
// never stolen, so a second chart cannot silently co-manage the same positions.
int MM131AcquireAccountLock(string name,double owner,double &holder)
{
   if(!GlobalVariableCheck(name) && !GlobalVariableTemp(name)) return -1;
   holder=GlobalVariableGet(name);
   if(holder!=0 && holder!=owner) return -2;
   if(!GlobalVariableSetOnCondition(name,owner,holder)) return -3;
   return 1;
}
#endif
#endif
