"""Deterministic supplied-candle NY 4H reference; requires tzdata on Windows."""
from datetime import datetime, time
from zoneinfo import ZoneInfo

NY = ZoneInfo("America/New_York")

def stamp(value):
    d = datetime.fromisoformat(value)
    if d.tzinfo is None:
        raise ValueError("Candle timestamps must include UTC offsets")
    return d.astimezone(NY)

def compute(symbol, trading_date, candles, current_time_ny, timezone="America/New_York"):
    if timezone != "America/New_York":
        raise ValueError("timezone must be America/New_York")
    day = datetime.fromisoformat(trading_date).date()
    now = stamp(current_time_ny)
    eligible = sorted((c for c in candles if stamp(c["open_time_ny"]).date() == day),
                      key=lambda c: stamp(c["open_time_ny"]).timestamp())
    end = datetime.combine(day, time(23,59,59), NY).isoformat()
    out = dict(status="NO_DATA", range_high=None, range_low=None, range_mid=None,
               range_width=None, range_start_ny=None, range_end_ny=end, lines=[])
    if not eligible:
        return out
    c = eligible[0]
    start, close = stamp(c["open_time_ny"]), stamp(c["close_time_ny"])
    out["range_start_ny"] = start.isoformat()
    if c["is_closed"] is not True or now.timestamp() < close.timestamp():
        out.update(status="PENDING_4H_CLOSE", warning="NO_TRADE_IF_UNCLOSED")
        return out
    hi, lo = float(c["high"]), float(c["low"])
    if hi < lo:
        raise ValueError("high must be >= low")
    metadata = dict(symbol=symbol, trading_date=trading_date, tz=timezone,
                    source_tf="4H", locked_at_ny=close.isoformat())
    out.update(status="LOCKED", range_high=hi, range_low=lo,
               range_mid=(hi+lo)/2, range_width=hi-lo,
               lines=[dict(name=name, price=price, start_ny=start.isoformat(),
                           end_ny=end, **metadata)
                      for name,price in [("4H_HIGH",hi),("4H_LOW",lo)]])
    return out
