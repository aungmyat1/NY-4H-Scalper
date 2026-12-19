#ifndef MST2_POLICY
#define MST2_POLICY
#ifdef __cplusplus
#include <cmath>
using std::floor;
using std::ceil;
#else
#define floor MathFloor
#define ceil MathCeil
#endif

// Stops round toward entry to avoid increasing the requested cash risk.
double MST2OneR(int side,double entry,double originalSL)
{
   if((side!=1 && side!=-1) || entry<=0 || originalSL<=0) return 0;
   double distance=(entry-originalSL)*side;
   if(distance<=0) return 0;
   double target=entry+side*distance;
   return target>0?target:0;
}
double MST2TargetCash(double originalRisk,double extraCash)
{
   if(originalRisk<=0 || extraCash<0) return 0;
   return originalRisk+extraCash;
}
double MST2StopRound(int side,double price,double tick)
{
   if((side!=1 && side!=-1) || price<=0 || tick<=0) return 0;
   return (side==1 ? ceil(price/tick-1e-9) : floor(price/tick+1e-9))*tick;
}
double MST2TargetRound(int side,double price,double tick)
{
   if((side!=1 && side!=-1) || price<=0 || tick<=0) return 0;
   return (side==1 ? ceil(price/tick-1e-9) : floor(price/tick+1e-9))*tick;
}
double MST2TrailRound(int side,double price,double tick)
{
   if((side!=1 && side!=-1) || price<=0 || tick<=0) return 0;
   return (side==1 ? floor(price/tick+1e-9) : ceil(price/tick-1e-9))*tick;
}
bool MST2StopValid(int side,double sl,double bid,double ask,double clearance)
{
   if(sl<=0 || bid<=0 || ask<bid || clearance<0) return false;
   return side==1 ? sl<bid-clearance : side==-1 && sl>ask+clearance;
}
bool MST2Tightens(int side,double oldsl,double next,double delta)
{
   if((side!=1 && side!=-1) || next<=0 || delta<0) return false;
   if(oldsl<=0) return true;
   return side==1 ? next>oldsl+delta : side==-1 && next<oldsl-delta;
}
int MST2Count(bool beyond,bool fresh,int previous)
{
   if(!beyond) return 0;
   if(!fresh) return previous;
   return previous+1;
}
// Spread overlay capped in account currency, returned as a per-lot price offset.
// Denominating the cap in cash keeps a 5-digit FX pair and a 2-digit gold
// contract under equivalent friction limits, unlike a raw-point cap.
double MST2SpreadOverlayPrice(double spreadPrice,double tickSize,double tickValue,double volume,double capCash)
{
   if(spreadPrice<0 || tickSize<=0 || tickValue<=0 || volume<=0 || capCash<0) return 0;
   double spreadCash=(spreadPrice/tickSize)*tickValue*volume;
   double usedCash=spreadCash<capCash?spreadCash:capCash;
   return (usedCash/(tickValue*volume))*tickSize;
}
#ifndef __cplusplus
#undef floor
#undef ceil
#endif
#endif
