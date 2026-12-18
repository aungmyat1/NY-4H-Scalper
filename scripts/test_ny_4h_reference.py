import unittest
from ny_4h_reference import compute

def candle(start="00:00:00", close="04:00:00", closed=True):
    return dict(open_time_ny="2026-12-18T"+start+"-05:00",
                close_time_ny="2026-12-18T"+close+"-05:00",
                high=45089.42,low=44503.8,is_closed=closed)
class Rules(unittest.TestCase):
    def calc(self,cs,now="2026-12-18T04:00:00-05:00"):
        return compute("BTCUSD","2026-12-18",cs,now)
    def test_locked(self):
        r=self.calc([candle()]);self.assertEqual(r["status"],"LOCKED")
        self.assertEqual(len(r["lines"]),2);self.assertEqual(r["range_end_ny"],"2026-12-18T23:59:59-05:00")
    def test_forming(self):
        r=self.calc([candle(closed=False)]);self.assertEqual(r["lines"],[])
        self.assertEqual(r["warning"],"NO_TRADE_IF_UNCLOSED")
    def test_clock_gate(self):
        self.assertEqual(self.calc([candle()],"2026-12-18T03:59:59-05:00")["status"],"PENDING_4H_CLOSE")
    def test_earliest_not_later_closed(self):
        self.assertEqual(self.calc([candle("04:00:00","08:00:00"),candle(closed=False)])["status"],"PENDING_4H_CLOSE")
    def test_fallback_earliest_present(self):
        r=self.calc([candle("04:00:00","08:00:00")],"2026-12-18T09:00:00-05:00")
        self.assertEqual(r["range_start_ny"],"2026-12-18T04:00:00-05:00")
    def test_no_data(self):
        self.assertEqual(self.calc([])["status"],"NO_DATA")
    def test_timezone(self):
        with self.assertRaises(ValueError):
            compute("BTCUSD","2026-12-18",[],"2026-12-18T04:00:00-05:00",timezone="UTC")
if __name__=="__main__":unittest.main()
