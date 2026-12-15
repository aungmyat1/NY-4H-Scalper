// Measurement-only hooks. Signal/P1/P2 formulas remain in the frozen P12 source.
input string InpExperimentId="EXP-NY4H-P12-FILL-01";
input string InpArmLabel="A_control";
int ftSignalsFile=INVALID_HANDLE,ftTradesFile=INVALID_HANDLE,ftSpecsFile=INVALID_HANDLE;
int ftRaw=0,ftNativeBlocked=0,ftAttempts=0,ftRegimeBlocks=0,ftSpreadBlocks=0,ftRiskBlocks=0,ftMarginBlocks=0,ftOrderRejects=0,ftFills=0,ftClosed=0;
long ftTicks=0;
int ftLifecycleFile=INVALID_HANDLE;
datetime ftLifecycleBar=0,ftObservedDay=0,ftResetObserved=0,ftCutoffObserved=0;
double ftRangeHigh=0,ftRangeLow=0; bool ftRangeLocked=false; int ftDailyFills=0;
double ftAuditMinRisk=0,ftAuditSpreadPct=0;
void FTContext(double hi,double lo,bool locked,int fills)
{ ftRangeHigh=locked ? hi : 0; ftRangeLow=locked ? lo : 0; ftRangeLocked=locked; ftDailyFills=fills; }
void FTAudit(int dir,double stop)
{
 MqlTick q; SymbolInfoTick(_Symbol,q);
 double entry=dir>0 ? q.ask : q.bid,loss=0;
 ftAuditMinRisk=OrderCalcProfit(dir>0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),entry,stop,loss) && loss<0 ? -loss : -1;
 double dist=MathAbs(entry-stop);
 ftAuditSpreadPct=dist>0 ? SymbolInfoInteger(_Symbol,SYMBOL_SPREAD)*_Point/dist*100 : -1;
}

int ftDirection=0;
ulong ftPosition=0;
bool ftActive=false;
datetime ftEntryTime=0;
double ftRequested=0,ftEntry=0,ftSL=0,ftTP=0,ftVolume=0,ftSpread=0,ftRiskPrice=0,ftRiskCash=0,ftMAE=0,ftMFE=0;
string ftSignalId="",ftEntrySignalId="",ftFillMode="";

string FTTime(datetime t) { return TimeToString(t,TIME_DATE|TIME_SECONDS); }
string FTNY(datetime t) { return FTTime(t+InpBTDayNYShiftHours*3600); }
void FTEvent(string phase,int direction,string reason,double sl=0,double tp=0,double lots=0)
{
 if(ftSignalsFile==INVALID_HANDLE) return;
 MqlTick q={}; SymbolInfoTick(_Symbol,q);
 FileWrite(ftSignalsFile,InpExperimentId,InpArmLabel,ftSignalId,phase,FTTime(TimeCurrent()),FTNY(TimeCurrent()),
    direction,DoubleToString(q.bid,8),DoubleToString(q.ask,8),DoubleToString(sl,8),DoubleToString(tp,8),DoubleToString(lots,8),reason,DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),8),
    DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPercent/100,8),DoubleToString(ftAuditMinRisk,8),DoubleToString(ftAuditSpreadPct,8),
    DoubleToString(ftRangeHigh,8),DoubleToString(ftRangeLow,8),ftRangeLocked,ftDailyFills,g_btHaltReason);
}
bool FTInit()
{
 if(!MQLInfoInteger(MQL_TESTER)) return false;
 string prefix=InpExperimentId+"_"+InpArmLabel;
 ftSignalsFile=FileOpen(prefix+"_signals.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
 ftTradesFile=FileOpen(prefix+"_trades.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
 ftSpecsFile=FileOpen(prefix+"_specs.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
 ftLifecycleFile=FileOpen(prefix+"_lifecycle.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
 FileWrite(ftLifecycleFile,"experiment_id","arm","server_time","ny_time","ny_day_start_server","ny_day_reset_observed_server","cutoff_observed_server","entry_window_active","range_high","range_low","range_locked","daily_fill_count","daily_net_winner_halt","daily_2pct_equity_halt","equity","risk_budget");
 if(ftSignalsFile==INVALID_HANDLE || ftTradesFile==INVALID_HANDLE || ftSpecsFile==INVALID_HANDLE || ftLifecycleFile==INVALID_HANDLE) return false;
 FileWrite(ftSignalsFile,"experiment_id","arm","signal_id","phase","server_time","ny_time","direction","bid","ask","sl","tp","volume","reason","equity_at_evaluation","dynamic_risk_budget_usd","min_lot_stop_loss_usd","spread_to_sl_pct","range_high","range_low","range_locked","daily_fill_count","daily_halt_reason");
 FileWrite(ftTradesFile,"experiment_id","arm","signal_id","position_id","direction","entry_server","entry_ny","requested_price","entry_price","initial_sl","initial_tp","volume","entry_spread_price","entry_slippage_price","initial_risk_price","initial_risk_cash","exit_server","exit_ny","exit_price","exit_reason","net_profit","net_r","mae_r","mfe_r","filling_mode");
 FileWrite(ftSpecsFile,"experiment_id","arm","initial_balance","risk_pct","contract_size","point","tick_size","tick_value","tick_value_loss","volume_min","volume_max","volume_step","stops_level","filling_flags","execution_mode","calc_mode","account_margin_mode","terminal_build","ny_shift","daily_start_hour","daily_end_hour","min_lot_policy");
 FileWrite(ftSpecsFile,InpExperimentId,InpArmLabel,DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2),DoubleToString(InpRiskPercent,4),
    DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_CONTRACT_SIZE),8),DoubleToString(_Point,10),
    DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),10),DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE),10),
    DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE_LOSS),10),DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),8),
    DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX),8),DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP),8),
    SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL),SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE),SymbolInfoInteger(_Symbol,SYMBOL_TRADE_EXEMODE),
    SymbolInfoInteger(_Symbol,SYMBOL_TRADE_CALC_MODE),AccountInfoInteger(ACCOUNT_MARGIN_MODE),TerminalInfoInteger(TERMINAL_BUILD),
    InpBTDayNYShiftHours,InpBTNYEntryStartHour,InpBTNYEntryEndHour,"REJECT minimum-volume overshoot; no volume fallback");
 FileFlush(ftSpecsFile);
 PrintFormat("EXP_ID=%s ARM=%s TELEMETRY_READY",InpExperimentId,InpArmLabel);
 return true;
}
void FTSetup(int direction,bool nativeAllowed,int positions,int dailyCount)
{
 ftRaw++; ftAuditMinRisk=-1; ftAuditSpreadPct=-1;
 ftSignalId=InpExperimentId+"_"+InpArmLabel+"_"+IntegerToString(ftRaw);
 FTEvent("SETUP",direction,StringFormat("native_allowed=%d positions=%d daily_fills=%d",nativeAllowed,positions,dailyCount));
 if(!nativeAllowed) { ftNativeBlocked++; FTEvent("BLOCK_NATIVE",direction,dailyCount>=3 ? "daily_cap" : "position_open"); }
}
void FTAttempt(int direction) { ftAttempts++; FTEvent("ENTRY_ATTEMPT",direction,""); }
void FTBlock(string stage,int direction)
{
 if(stage=="REGIME") ftRegimeBlocks++;
 else if(stage=="SPREAD") ftSpreadBlocks++;
 else if(stage=="RISK") ftRiskBlocks++;
 else if(stage=="MARGIN") ftMarginBlocks++;
 FTEvent("BLOCK_"+stage,direction,stage=="SESSION_OR_HALT" && g_btEntryHalted ? g_btHaltReason : stage);
}
void FTPrepare(int direction,double requested,double sl,double tp,double volume,double spread)
{
 ftDirection=direction; ftRequested=requested; ftSL=sl; ftTP=tp; ftVolume=volume; ftSpread=spread;
 FTEvent("REQUEST",direction,"",sl,tp,volume);
}
void FTUpdateExtreme(double liquidate)
{
 if(ftRiskPrice<=0) return;
 double r=(ftDirection>0 ? liquidate-ftEntry : ftEntry-liquidate)/ftRiskPrice;
 ftMFE=MathMax(ftMFE,r); ftMAE=MathMin(ftMAE,r);
}
bool FTSelect(ulong magic)
{
 for(int i=PositionsTotal()-1;i>=0;i--)
 {
  if(PositionGetTicket(i)>0 && PositionGetString(POSITION_SYMBOL)==_Symbol && (ulong)PositionGetInteger(POSITION_MAGIC)==magic) return true;
 }
 return false;
}
void FTCapture(ulong magic)
{
 if(!FTSelect(magic)) return;
 ftPosition=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
 ftEntry=PositionGetDouble(POSITION_PRICE_OPEN); ftSL=PositionGetDouble(POSITION_SL); ftTP=PositionGetDouble(POSITION_TP);
 ftVolume=PositionGetDouble(POSITION_VOLUME); ftEntryTime=(datetime)PositionGetInteger(POSITION_TIME);
 ftDirection=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY ? 1 : -1;
 ftRiskPrice=MathAbs(ftEntry-ftSL); ftRiskCash=0;
 ftEntrySignalId=ftSignalId;
 double loss=0;
 if(OrderCalcProfit(ftDirection>0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,ftVolume,ftEntry,ftSL,loss) && loss<0) ftRiskCash=-loss;
 ftMAE=0; ftMFE=0; ftActive=true;
 MqlTick q; if(SymbolInfoTick(_Symbol,q)) FTUpdateExtreme(ftDirection>0 ? q.bid : q.ask);
}
void FTResult(CTrade &trade,bool filled,ulong magic)
{
 ftFillMode=EnumToString(trade.RequestTypeFilling());
 FTEvent(filled ? "FILLED" : "ORDER_REJECT",ftDirection,StringFormat("retcode=%u deal=%I64u filling=%s",trade.ResultRetcode(),trade.ResultDeal(),ftFillMode),ftSL,ftTP,ftVolume);
 if(filled) { ftFills++; FTCapture(magic); }
 else ftOrderRejects++;
}
void FTFinalize()
{
 if(!ftActive || !HistorySelect(ftEntryTime,TimeCurrent())) return;
 double net=0,exitPrice=0; datetime exitTime=0; long reason=-1;
 for(int i=0;i<HistoryDealsTotal();i++)
 {
  ulong ticket=HistoryDealGetTicket(i);
  if(ticket==0 || (ulong)HistoryDealGetInteger(ticket,DEAL_POSITION_ID)!=ftPosition) continue;
  net+=HistoryDealGetDouble(ticket,DEAL_PROFIT)+HistoryDealGetDouble(ticket,DEAL_COMMISSION)+HistoryDealGetDouble(ticket,DEAL_SWAP)+HistoryDealGetDouble(ticket,DEAL_FEE);
  long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
  if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY)
  { exitPrice=HistoryDealGetDouble(ticket,DEAL_PRICE); exitTime=(datetime)HistoryDealGetInteger(ticket,DEAL_TIME); reason=HistoryDealGetInteger(ticket,DEAL_REASON); }
 }
 if(exitTime==0) return;
 FTUpdateExtreme(exitPrice);
 string classification=reason==DEAL_REASON_SL ? "STOP_LOSS" : reason==DEAL_REASON_TP ? "TAKE_PROFIT_2R" :
    exitTime>=FillNYDayStart(ftEntryTime,InpBTDayNYShiftHours)+InpBTNYEntryEndHour*3600 ? "NY_SESSION_CUTOFF" : "OTHER_EXPERT_OR_TEST_END";
 FileWrite(ftTradesFile,InpExperimentId,InpArmLabel,ftEntrySignalId,ftPosition,ftDirection,FTTime(ftEntryTime),FTNY(ftEntryTime),
    DoubleToString(ftRequested,8),DoubleToString(ftEntry,8),DoubleToString(ftSL,8),DoubleToString(ftTP,8),DoubleToString(ftVolume,8),
    DoubleToString(ftSpread,8),DoubleToString(ftDirection>0 ? ftEntry-ftRequested : ftRequested-ftEntry,8),
    DoubleToString(ftRiskPrice,8),DoubleToString(ftRiskCash,8),FTTime(exitTime),FTNY(exitTime),DoubleToString(exitPrice,8),classification,
    DoubleToString(net,8),ftRiskCash>0 ? DoubleToString(net/ftRiskCash,8) : "",DoubleToString(ftMAE,8),DoubleToString(ftMFE,8),ftFillMode);
 FileFlush(ftTradesFile); FileFlush(ftSignalsFile);
 ftClosed++; ftActive=false;
 PrintFormat("EXP_ID=%s ARM=%s CLOSED position=%I64u reason=%s net=%.8f MAE_R=%.5f MFE_R=%.5f",InpExperimentId,InpArmLabel,ftPosition,classification,net,ftMAE,ftMFE);
}
void FTOnTick(ulong magic)
{
 ftTicks++;
 bool open=FTSelect(magic);
 if(ftActive && !open) FTFinalize();
 if(open && !ftActive) FTCapture(magic);
 if(ftActive && open)
 { MqlTick q; if(SymbolInfoTick(_Symbol,q)) FTUpdateExtreme(ftDirection>0 ? q.bid : q.ask); }
}
void FTDeinit(ulong magic)
{
 FTOnTick(magic); ftTicks--;
 PrintFormat("EXP_ID=%s ARM=%s FT_SUMMARY raw_setups=%d native_blocks=%d entry_attempts=%d regime_blocks=%d spread_blocks=%d risk_blocks=%d margin_blocks=%d order_rejects=%d confirmed_fills=%d closed_positions=%d unclosed=%d ticks_observed=%I64d",InpExperimentId,InpArmLabel,ftRaw,ftNativeBlocked,ftAttempts,ftRegimeBlocks,ftSpreadBlocks,ftRiskBlocks,ftMarginBlocks,ftOrderRejects,ftFills,ftClosed,ftActive,ftTicks);
 if(ftSignalsFile!=INVALID_HANDLE) FileClose(ftSignalsFile);
 if(ftTradesFile!=INVALID_HANDLE) FileClose(ftTradesFile);
 if(ftSpecsFile!=INVALID_HANDLE) FileClose(ftSpecsFile);
 if(ftLifecycleFile!=INVALID_HANDLE) FileClose(ftLifecycleFile);
}

void FTLifecycle()
{
 datetime now=TimeCurrent(),day=FillNYDayStart(now,InpBTDayNYShiftHours);
 if(day!=ftObservedDay) { ftObservedDay=day; ftResetObserved=now; ftCutoffObserved=0; }
 if(ftCutoffObserved==0 && FillNYMinute(now,InpBTDayNYShiftHours)>=InpBTNYEntryEndHour*60) ftCutoffObserved=now;
 datetime bar=iTime(_Symbol,PERIOD_M5,0);
 if(bar==ftLifecycleBar) return;
 ftLifecycleBar=bar;
 FileWrite(ftLifecycleFile,InpExperimentId,InpArmLabel,FTTime(now),FTNY(now),FTTime(day),FTTime(ftResetObserved),ftCutoffObserved>0 ? FTTime(ftCutoffObserved) : "",
    FillEntryClock(now,InpBTDayNYShiftHours,InpBTNYEntryStartHour,InpBTNYEntryEndHour),DoubleToString(ftRangeHigh,8),DoubleToString(ftRangeLow,8),ftRangeLocked,
    ftDailyFills,g_btHaltReason=="daily_net_winner_halt",g_btHaltReason=="daily_2pct_equity_halt",DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),8),DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPercent/100,8));
}
