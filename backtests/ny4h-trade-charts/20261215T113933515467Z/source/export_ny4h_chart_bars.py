"""Export matching M5 candles in a separate non-trading MT5 tester instance."""
from datetime import datetime,timezone
from pathlib import Path
import shutil,sys
from run_ny4h_multiday import ROOT,INSTALL,runtime,config,launch
sys.path.insert(0,str(ROOT/'strategy_db'))
from prepare_backtests import compile_ea

def main():
    stamp=datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    source=ROOT/'ea/experiments/chart-view/ExportChartBars.mq5'
    out=ROOT/'backtests/ny4h-trade-charts'/stamp;out.mkdir(parents=True)
    (ROOT/'backtests/NY4H_TRADE_CHARTS_LATEST.txt').write_text(str(out))
    ok,detail=compile_ea(INSTALL/'metaeditor64.exe',source,out/'export-compile.log')
    if not ok:raise RuntimeError(detail)
    clean=runtime(stamp,'CHART');dest=clean/'MQL5/Experts/Chart';dest.mkdir(parents=True)
    shutil.copy2(source.with_suffix('.ex5'),dest/'ExportChartBars.ex5')
    launch(clean,out,config('Chart\\ExportChartBars.ex5','','NY4H_ChartExport',10000),'NY4H_ChartExport')
    print('Exported non-trading candles:',out)

if __name__=='__main__':main()
