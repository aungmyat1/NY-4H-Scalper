// Included AFTER the frozen production manager, whose event handlers are renamed.
// This file refuses to execute outside Strategy Tester. All entries are fixtures.
input int TestScenario=0; // 0 active, 1 preview, 2 disabled, 3 foreign magic, 4 pre-existing, 5 lock, 6 invalid inputs
input int TestSide=1;
input int TestMaxPositions=20;
input int TestHoldSeconds=1800;
input int TestExpectedExtraCash=2;
input bool TestRequireLatch=false;
input bool TestRequireTrail=false;
input bool TestRequirePartial=false;
input bool TestSeedWithSL=false;
input double TestSeedSLDistance=100.0;
input bool TestDuplicateCallbacks=false;
input bool TestReinitializeOnce=false;
input bool TestRequireNoUnprotected=false; // F07: preserved SL must not raise a false unprotected alarm
input double TestSpreadCapCash=-1.0;       // Mode 1/2 spread overlay cash cap to assert (-1 = skip)

CTrade fixture;
int audit=INVALID_HANDLE,checks=0,failures=0,seeds=0,protected_count=0,latches=0,trail_moves=0,partials=0;
bool initialized=false,blocked=false,setup=false,saw_protection=false,saw_hit=false,saw_partial=false;
bool reinitialized=false;
bool saw_unprotected=false;
ulong active_ticket=0,active_id=0;
double previous_sl=0,previous_tp=0,previous_volume=0;
datetime opened_at=0,next_fixture=0;

void Event(string phase,string detail)
{
   if(audit!=INVALID_HANDLE)
   {
      FileWrite(audit,(long)TimeCurrent(),phase,active_ticket,active_id,previous_sl,previous_tp,detail);
      FileFlush(audit);
   }
}
void Verify(bool passed,string detail)
{
   checks++;
   if(!passed)
   {
      failures++;
      if(failures<=30) { Event("FAIL",detail); Print("MST_TEST_FAIL ",detail); }
   }
}
bool Seed()
{
   MqlTick q;
   if(!SymbolInfoTick(_Symbol,q) || q.ask<=0 || q.bid<=0) return false;
   // Symbols with a daily maintenance break (e.g. XAUUSD) reject entries while closed.
   // That is a harness scheduling artifact, not a manager defect, so skip the attempt.
   if((ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_MODE)!=SYMBOL_TRADE_MODE_FULL) return false;
   fixture.SetExpertMagicNumber(TestScenario==3?777:0);
   fixture.SetTypeFillingBySymbol(_Symbol);
   double seedSL=TestSeedWithSL?(TestSide==1?q.ask-TestSeedSLDistance:q.bid+TestSeedSLDistance):0;
   bool sent=TestSide==1?fixture.Buy(0.1,_Symbol,0,seedSL,0,"VALIDATION_FIXTURE"):
                          fixture.Sell(0.1,_Symbol,0,seedSL,0,"VALIDATION_FIXTURE");
   uint rc=fixture.ResultRetcode();
   if(!sent || rc!=TRADE_RETCODE_DONE)
   {
      // Market-closed rejections are a scheduling artifact; retry later instead of failing.
      if(rc==TRADE_RETCODE_MARKET_CLOSED || rc==TRADE_RETCODE_TRADE_DISABLED) { next_fixture=TimeCurrent()+300; return false; }
      Verify(false,"fixture entry rejected "+fixture.ResultRetcodeDescription()); return false;
   }
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket>0 && PositionGetString(POSITION_SYMBOL)==_Symbol)
      {
         active_ticket=ticket; active_id=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
         opened_at=TimeCurrent(); seeds++; saw_protection=false; saw_hit=false; saw_partial=false;
         previous_sl=0; previous_tp=0; previous_volume=PositionGetDouble(POSITION_VOLUME);
         Event("FIXTURE_ENTRY",TestSide==1?"BUY":"SELL");
         return true;
      }
   }
   Verify(false,"fixture position not found after accepted order"); return false;
}
bool ShouldManage() { return TestScenario==0 || (TestScenario==4 && InpAdoptExisting); }

int OnInit()
{
   if(!MQLInfoInteger(MQL_TESTER)) return INIT_FAILED;
   audit=FileOpen("MST_VALIDATION.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',',CP_UTF8);
   if(audit==INVALID_HANDLE) return INIT_FAILED;
   FileWrite(audit,"server_time","phase","ticket","position_id","sl","tp","detail");
   PrintFormat("MST_TEST_CONTEXT login=%I64d trade_mode=%I64d margin_mode=%I64d currency=%s tick=%.10f point=%.10f",
      AccountInfoInteger(ACCOUNT_LOGIN),AccountInfoInteger(ACCOUNT_TRADE_MODE),
      AccountInfoInteger(ACCOUNT_MARGIN_MODE),AccountInfoString(ACCOUNT_CURRENCY),
      SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),SymbolInfoDouble(_Symbol,SYMBOL_POINT));
   return INIT_SUCCEEDED;
}
void Observe()
{
   if(active_ticket==0 || !PositionSelectByTicket(active_ticket)) return;
   double sl=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP),vol=PositionGetDouble(POSITION_VOLUME);
   if(!ShouldManage())
   {
      Verify(sl==0 && tp==0 && MathAbs(vol-0.1)<1e-8,"blocked scenario modified fixture");
   }
   else
   {
      if(sl>0 && !saw_protection)
      {
         saw_protection=true; protected_count++;
         double risk=0,gain=0;
         ENUM_ORDER_TYPE side=TestSide==1?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
         double entry=PositionGetDouble(POSITION_PRICE_OPEN);
         Verify(OrderCalcProfit(side,_Symbol,0.1,entry,sl,risk),"cannot calculate fixture SL risk");
         // A fixture that supplies its own SL (fallback scenario) is not budget-sized.
         if(!TestSeedWithSL) Verify(risk<0 && -risk<=InpRiskUSD+0.02,"initial SL exceeds cash risk budget");
         // The manager may legitimately skip a plan (budget/clearance) and leave the
         // fixture's own SL in place. Only assert a target when it actually acted.
         bool managerActed=Has(active_id,"READY");
         if(!InpEnableTrailAfterTP1 && managerActed)
         {
            Verify(tp>0,"hard target absent when initial SL set");
            Verify(OrderCalcProfit(side,_Symbol,0.1,entry,tp,gain),"cannot value hard TP");
            // The 1R + fixed-cash target is specific to mode 3; modes 1/2 add a
            // commission and cash-capped spread overlay instead.
            if(InpTargetMode==MST_TARGET_ONE_R_PLUS_CASH)
               Verify(MathAbs(gain-(-risk+TestExpectedExtraCash))<=0.03,"hard TP not original 1R plus expected cash");
         }
         else if(InpEnableTrailAfterTP1 && managerActed) Verify(tp==0,"runner unexpectedly has hard TP");
         // F07: a preserved existing SL must never be reported as unprotected.
         if(TestRequireNoUnprotected)
         {
            Verify(sl>0,"F07 fixture lost its preserved SL");
            Verify(UnprotectedCount()==0,"F07 false unprotected alarm on a preserved SL");
         }
         // Mode 1/2 spread overlay: TP1 = rulesTP + side*spread, where the overlay
         // is cash-capped. Measure the overlay against the manager's FROZEN original
         // SL, not the live one (which may already have ratcheted to breakeven).
         if(TestSpreadCapCash>=0.0 && tp>0 && managerActed)
         {
            double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
            double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
            double frozenSL=Get(active_id,"SL");
            // MST2OneR takes a direction of +1/-1, not an ENUM_ORDER_TYPE (BUY=0).
            int dir=TestSide==1?1:-1;
            double oneRTarget=MST2OneR(dir,entry,frozenSL);
            Verify(oneRTarget>0,"F-spread: frozen original SL did not yield a 1R target");
            double overlayPrice=MathAbs(tp-entry)-MathAbs(oneRTarget-entry);
            // rulesTP already contains the round-turn commission, so the measured
            // delta is commission + spread. Isolate the spread overlay.
            double commissionCash=InpCommissionPerLotRT*0.1;
            double overlayCash=(overlayPrice/tickSize)*tickValue*0.1-commissionCash;
            // Non-vacuous: the overlay must be a real, non-negative cash amount.
            Verify(overlayCash>=-0.02,"F-spread: overlay cash is negative (measurement broken)");
            Verify(overlayCash<=TestSpreadCapCash+0.02,
                   StringFormat("spread overlay cash %.4f exceeds cap %.4f",overlayCash,TestSpreadCapCash));
            Event("SPREAD_OVERLAY",StringFormat("cash=%.4f cap=%.4f comm=%.4f oneR=%.5f tp=%.5f",overlayCash,TestSpreadCapCash,commissionCash,oneRTarget,tp));
         }
         Event("PROTECTED","initial protection observed");
      }
      if(!saw_protection && TimeCurrent()-opened_at>=30) Verify(false,"no initial SL within 30 simulated seconds");
      if(previous_sl>0 && sl>0)
         Verify(TestSide==1?sl>=previous_sl-1e-8:sl<=previous_sl+1e-8,"SL loosened");
      bool hit=Has(active_id,"HIT") && Get(active_id,"HIT")==1;
      if(hit && !saw_hit)
      {
         saw_hit=true; latches++;
         Verify(Get(active_id,"CNT")>=InpConfirmTicksForTP1,"TP1 latch before required distinct quotes");
         Event("TP1_LATCH","manager confirmed milestone");
      }
      if(saw_hit && previous_sl>0 && MathAbs(sl-previous_sl)>1e-8) trail_moves++;
      if(vol<previous_volume-1e-8 && !saw_partial) { saw_partial=true; partials++; Event("PARTIAL","volume reduced"); }
      if(sl!=previous_sl || tp!=previous_tp)
      { previous_sl=sl; previous_tp=tp; Event("LEVELS","broker position readback"); }
   }
   // The manager records an UNPROT marker only when it skips a plan and the
   // ticket genuinely has no broker SL. Detect it from the manager's own state.
   if(active_id>0 && Has(active_id,"UNPROT"))
   {
      if(!saw_unprotected)
      {
         saw_unprotected=true;
         Event("UNPROTECTED","manager flagged an unprotected ticket");
      }
      if(TestRequireNoUnprotected) Verify(false,"unprotected marker set on a preserved-SL fixture");
   }
   previous_sl=sl;previous_tp=tp;previous_volume=vol;
}
void OnTick()
{
   if(!MQLInfoInteger(MQL_TESTER)) return;
   if(!setup)
   {
      // Scenario 4 seeds before the manager starts. Retry until the symbol is
      // tradable instead of giving up on the first tick of a maintenance break.
      if(TestScenario==4 && !Seed()) return;
      setup=true;
      if(TestScenario==5)
      {
         string lock="MM131_LOCK_"+(string)AccountInfoInteger(ACCOUNT_LOGIN);
         GlobalVariableTemp(lock);GlobalVariableSet(lock,123456789);
      }
      int code=ManagerInit();initialized=(code==INIT_SUCCEEDED);
      blocked=(TestScenario==5 || TestScenario==6);
      Verify(blocked?!initialized:initialized,"unexpected manager initialization outcome");
      Event("MANAGER_INIT",(string)code);
      if(blocked || !initialized) return;
   }
   if(blocked || !initialized) return;
   if(active_ticket>0 && !PositionSelectByTicket(active_ticket))
   { Event("FIXTURE_EXIT","position closed by tester broker"); active_ticket=0; next_fixture=TimeCurrent()+60; }
   int maxpos=(TestScenario==4?1:TestMaxPositions);
   if(active_ticket==0 && seeds<maxpos && TimeCurrent()>=next_fixture) Seed();
   ManagerTick();
   if(TestDuplicateCallbacks && active_id>0 && Has(active_id,"READY"))
   {
      double count=Get(active_id,"CNT"); ManagerTick();
      Verify(Get(active_id,"CNT")==count,"duplicate callback counted an unchanged symbol quote twice");
   }
   Observe();
   if(TestReinitializeOnce && saw_protection && !reinitialized && active_id>0)
   {
      reinitialized=true;
      double savedSL=Get(active_id,"SL"),savedTP=Get(active_id,"TP1"),savedV=Get(active_id,"V0");
      ManagerDeinit(REASON_RECOMPILE);
      // Reset volatile caches to emulate a fresh program load, retaining tester GVs.
      ArrayResize(g_atr,0);ArrayResize(g_existing,0);g_storage_failed=false;
      initialized=(ManagerInit()==INIT_SUCCEEDED);
      Verify(initialized,"manager reinitialization failed");
      Verify(Get(active_id,"SL")==savedSL && Get(active_id,"TP1")==savedTP && Get(active_id,"V0")==savedV,
             "reinitialization changed frozen risk or target");
      Event("REINITIALIZED","frozen state unchanged; volatile caches reset by fixture");
   }
   if(active_ticket>0 && PositionSelectByTicket(active_ticket) && TimeCurrent()-opened_at>=TestHoldSeconds)
   {
      bool ok=fixture.PositionClose(active_ticket);
      Verify(ok && fixture.ResultRetcode()==TRADE_RETCODE_DONE,"fixture timeout close rejected");
   }
}
double OnTester()
{
   Verify(setup,"no simulated ticks or initialization");
   if(TestScenario!=5 && TestScenario!=6)
   {
      Verify(seeds>0,"no fixture opened");
      if(ShouldManage()) Verify(protected_count>0,"no protected fixture observed");
      else Verify(protected_count==0,"protection occurred in blocked scenario");
   }
   if(TestRequireLatch) Verify(latches>0,"runner latch coverage absent");
   if(TestRequireTrail) Verify(trail_moves>0,"runner trailing coverage absent");
   if(TestRequirePartial) Verify(partials>0,"partial-close coverage absent");
   if(TestRequireNoUnprotected) Verify(!saw_unprotected,"unprotected notice emitted for a protected fixture");
   int h=FileOpen("MST_SUMMARY.json",FILE_WRITE|FILE_TXT|FILE_ANSI,',',CP_UTF8);
   if(h!=INVALID_HANDLE)
   {
      FileWriteString(h,StringFormat("{\"checks\":%d,\"failures\":%d,\"seeds\":%d,\"protected\":%d,\"latches\":%d,\"trail_moves\":%d,\"partials\":%d,\"unprotected\":%s,\"initialized\":%s}",
         checks,failures,seeds,protected_count,latches,trail_moves,partials,saw_unprotected?"true":"false",initialized?"true":"false"));
      FileClose(h);
   }
   PrintFormat("MST_TEST_RESULT checks=%d failures=%d seeds=%d protected=%d latches=%d trails=%d partials=%d",
               checks,failures,seeds,protected_count,latches,trail_moves,partials);
   return failures==0?1:-failures;
}
void OnDeinit(const int reason)
{
   if(initialized) ManagerDeinit(reason);
   if(audit!=INVALID_HANDLE) FileClose(audit);
}
