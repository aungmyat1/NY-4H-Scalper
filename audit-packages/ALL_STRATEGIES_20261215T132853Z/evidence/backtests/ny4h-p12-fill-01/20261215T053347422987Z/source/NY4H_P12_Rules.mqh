// Closed-H1 regime hypothesis: fade ranges or trade with a clear EMA trend.
bool P12RegimeAllowed(int direction,double close,double ema,double older,
                     double atr,double olderAtr,double slopeLimit,double expansionLimit)
{
 if(!MathIsValidNumber(close) || !MathIsValidNumber(ema) || !MathIsValidNumber(older) ||
    !MathIsValidNumber(atr) || !MathIsValidNumber(olderAtr) || ema==EMPTY_VALUE || older==EMPTY_VALUE || atr==EMPTY_VALUE || olderAtr==EMPTY_VALUE) return false;
 if((direction!=1 && direction!=-1) || close<=0 || ema<=0 || older<=0 || atr<=0 || olderAtr<=0 || slopeLimit<0 || expansionLimit<1) return false;
 double slope=(ema-older)/atr;
 bool range=MathAbs(slope)<=slopeLimit && atr/olderAtr<=expansionLimit;
 if(range) return true;
 if(close>ema && slope>slopeLimit) return direction>0;
 if(close<ema && slope< -slopeLimit) return direction<0;
 return false;
}
double P12SweepStop(int direction,double extreme,double atr,double spread,double multiplier)
{
 if(!MathIsValidNumber(extreme) || !MathIsValidNumber(atr) || !MathIsValidNumber(spread) ||
    !MathIsValidNumber(multiplier) || atr==EMPTY_VALUE) return 0;
 if((direction!=1 && direction!=-1) || extreme<=0 || atr<=0 || spread<0 || multiplier<0) return 0;
 double buffer=multiplier*atr+spread;
 return direction>0 ? extreme-buffer : extreme+buffer;
}
