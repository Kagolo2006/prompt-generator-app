//+------------------------------------------------------------------+
//|                                      Market Structure Detector.mq5|
//|                          Market Structure CHoCH/BOS Detection EA  |
//+------------------------------------------------------------------+
#property copyright "Market Structure CHoCH/BOS Detector"
#property link      ""
#property version   "1.10"

//--- Input parameters
input group "=== Fractal Detection ==="
input int      FractalLength = 5;           // Fractal Detection Length (min 3)

input group "=== Visual Settings ==="
input bool     ShowBullish = true;          // Show Bullish Structures
input color    BullishColor = clrLimeGreen; // Bullish Color
input bool     ShowBearish = true;          // Show Bearish Structures
input color    BearishColor = clrRed;       // Bearish Color
input bool     ShowSupport = false;         // Show Support Lines
input color    SupportColor = clrLimeGreen; // Support Color
input bool     ShowResistance = false;      // Show Resistance Lines
input color    ResistanceColor = clrRed;    // Resistance Color
input bool     ShowDashboard = true;        // Show Statistics Dashboard

input group "=== Order Blocks (Simple) ==="
input bool     ShowOrderBlocks = true;      // Show Order Blocks (Zones)
input int      MaxOrderBlocks = 4;          // Maximum zones to keep on chart
input int      OBLookback = 25;             // Lookback bars to find OB candle
input bool     ShowOBLabels = true;         // Show OB labels
input int      OBLabelFontSize = 8;         // OB label font size
input bool     ExtendOBRight = true;        // Extend zones to the right
input bool     RemoveInvalidatedOB = true;  // Remove zones once invalidated
input color    DemandColor = clrGreen;      // Demand zone color (bullish OB)
input color    SupplyColor = clrTomato;     // Supply zone color (bearish OB)

//--- Global variables
struct Fractal {
   double value;
   int location;
   bool isCrossed;
   datetime time;
};

struct OrderBlock {
   bool isDemand;          // true = demand, false = supply
   datetime startTime;     // left time (origin candle time)
   datetime endTime;       // right time (updated to current bar)
   double proximal;        // near boundary to current price (demand: high, supply: low)
   double distal;          // far boundary (demand: low, supply: high)
   int sourceShift;        // candle shift used to define OB
   bool active;            // active until invalidated
   string rectName;        // rectangle object name
   string labelName;       // label object name
};

Fractal upperFractal;
Fractal lowerFractal;

int orderState = 0;  // -1 = bearish, 0 = neutral, 1 = bullish
int bullMsCount = 0;
int bearMsCount = 0;
int bullFractalCount = 0;
int bearFractalCount = 0;

string supportLineName = "Support_Level";
string resistanceLineName = "Resistance_Level";
bool brokenSupport = false;
bool brokenResistance = false;
double supportLevel = 0;
double resistanceLevel = 0;

datetime lastBarTime = 0;

// Order blocks storage
OrderBlock orderBlocks[];

//--- Forward declarations
void AnalyzeMarketStructure();
bool IsBullishFractal(int shift);
bool IsBearishFractal(int shift);
void CheckBullishBreak();
void CheckBearishBreak();
void SetSupportLevel(int fractalShift);
void SetResistanceLevel(int fractalShift);
void UpdateSupportResistanceLevels();
void UpdateDashboard();

// OB helpers
int  FindNearestBearishBefore(int startShift, int maxLookback);
int  FindNearestBullishBefore(int startShift, int maxLookback);
void AddOrderBlock(bool isDemand, int candleShift);
void UpdateOrderBlocks();
void TrimOrderBlocksIfNeeded();
void DeleteOrderBlockByIndex(int idx);

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit() {
   if(FractalLength < 3) {
      Print("Fractal Length must be at least 3");
      return(INIT_PARAMETERS_INCORRECT);
   }
   
   upperFractal.value = 0;
   upperFractal.location = 0;
   upperFractal.isCrossed = false;
   upperFractal.time = 0;
   
   lowerFractal.value = 0;
   lowerFractal.location = 0;
   lowerFractal.isCrossed = false;
   lowerFractal.time = 0;
   
   lastBarTime = iTime(_Symbol, PERIOD_CURRENT, 0);
   
   ArrayResize(orderBlocks, 0);
   
   Print("Market Structure Detector EA initialized successfully (v", __FILE__, ")");
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                  |
//+------------------------------------------------------------------+
void OnDeinit(const int reason) {
   ObjectsDeleteAll(0, "MS_");
   ObjectDelete(0, supportLineName);
   ObjectDelete(0, resistanceLineName);
   Comment("");
}

//+------------------------------------------------------------------+
//| Expert tick function                                              |
//+------------------------------------------------------------------+
void OnTick() {
   // Check for new bar
   datetime currentBarTime = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(currentBarTime == lastBarTime)
      return;
   lastBarTime = currentBarTime;
   
   // Analyze market structure
   AnalyzeMarketStructure();
   
   // Update OB zones (extend and invalidate)
   if(ShowOrderBlocks)
      UpdateOrderBlocks();
   
   // Update display
   if(ShowDashboard) {
      UpdateDashboard();
   }
}

//+------------------------------------------------------------------+
//| Analyze market structure                                          |
//+------------------------------------------------------------------+
void AnalyzeMarketStructure() {
   int bars = iBars(_Symbol, PERIOD_CURRENT);
   if(bars < FractalLength + 10)
      return;
   
   int p = FractalLength / 2;
   
   // Check recent bars for fractals (check last 10 bars)
   for(int i = p + 1; i <= p + 10; i++) {
      if(i >= bars)
         continue;
      
      // Detect bullish fractal
      if(IsBullishFractal(i)) {
         double fractalHigh = iHigh(_Symbol, PERIOD_CURRENT, i);
         datetime fractalTime = iTime(_Symbol, PERIOD_CURRENT, i);
         
         // Only update if this is a new fractal
         if(fractalTime != upperFractal.time || fractalHigh != upperFractal.value) {
            bullFractalCount++;
            upperFractal.value = fractalHigh;
            upperFractal.location = i;
            upperFractal.isCrossed = false;
            upperFractal.time = fractalTime;
         }
      }
      
      // Detect bearish fractal
      if(IsBearishFractal(i)) {
         double fractalLow = iLow(_Symbol, PERIOD_CURRENT, i);
         datetime fractalTime = iTime(_Symbol, PERIOD_CURRENT, i);
         
         // Only update if this is a new fractal
         if(fractalTime != lowerFractal.time || fractalLow != lowerFractal.value) {
            bearFractalCount++;
            lowerFractal.value = fractalLow;
            lowerFractal.location = i;
            lowerFractal.isCrossed = false;
            lowerFractal.time = fractalTime;
         }
      }
   }
   
   // Check for structure breaks on the last closed bar
   CheckBullishBreak();
   CheckBearishBreak();
   UpdateSupportResistanceLevels();
}

//+------------------------------------------------------------------+
//| Check if bullish fractal formed                                   |
//+------------------------------------------------------------------+
bool IsBullishFractal(int shift) {
   int p = FractalLength / 2;
   double centerHigh = iHigh(_Symbol, PERIOD_CURRENT, shift);
   
   // Check if center is highest
   for(int i = 0; i < FractalLength; i++) {
      if(i != p) {
         double high = iHigh(_Symbol, PERIOD_CURRENT, shift - p + i);
         if(high >= centerHigh)
            return false;
      }
   }
   return true;
}

//+------------------------------------------------------------------+
//| Check if bearish fractal formed                                   |
//+------------------------------------------------------------------+
bool IsBearishFractal(int shift) {
   int p = FractalLength / 2;
   double centerLow = iLow(_Symbol, PERIOD_CURRENT, shift);
   
   // Check if center is lowest
   for(int i = 0; i < FractalLength; i++) {
      if(i != p) {
         double low = iLow(_Symbol, PERIOD_CURRENT, shift - p + i);
         if(low <= centerLow)
            return false;
      }
   }
   return true;
}

//+------------------------------------------------------------------+
//| Check for bullish structure break                                 |
//+------------------------------------------------------------------+
void CheckBullishBreak() {
   if(upperFractal.value > 0 && !upperFractal.isCrossed) {
      double currentClose = iClose(_Symbol, PERIOD_CURRENT, 1);
      double prevClose = iClose(_Symbol, PERIOD_CURRENT, 2);
      
      if(currentClose > upperFractal.value && prevClose <= upperFractal.value) {
         datetime currentTime = iTime(_Symbol, PERIOD_CURRENT, 1);
         
         // Draw structure line
         string lineName = "MS_Bull_" + TimeToString(currentTime);
         
         if(ShowBullish) {
            ObjectCreate(0, lineName, OBJ_TREND, 0, upperFractal.time, 
                        upperFractal.value, currentTime, upperFractal.value);
            ObjectSetInteger(0, lineName, OBJPROP_COLOR, BullishColor);
            ObjectSetInteger(0, lineName, OBJPROP_WIDTH, 2);
            ObjectSetInteger(0, lineName, OBJPROP_RAY_RIGHT, false);
            ObjectSetInteger(0, lineName, OBJPROP_BACK, true);
         }
         
         // Determine structure type
         string structureType = (orderState == -1) ? "ChoCH" : "BOS";
         string labelName = "MS_Label_" + TimeToString(currentTime);
         
         if(ShowBullish) {
            datetime midTime = upperFractal.time + (currentTime - upperFractal.time) / 2;
            ObjectCreate(0, labelName, OBJ_TEXT, 0, midTime, upperFractal.value);
            ObjectSetString(0, labelName, OBJPROP_TEXT, structureType);
            ObjectSetInteger(0, labelName, OBJPROP_COLOR, BullishColor);
            ObjectSetInteger(0, labelName, OBJPROP_FONTSIZE, 9);
            ObjectSetInteger(0, labelName, OBJPROP_ANCHOR, ANCHOR_LOWER);
         }
         
         // Set support level
         if(ShowSupport) {
            SetSupportLevel(upperFractal.location);
         }
         
         // Create Demand OB (last bearish candle before break)
         if(ShowOrderBlocks) {
            int obShift = FindNearestBearishBefore(1, OBLookback);
            if(obShift > 1) {
               AddOrderBlock(true, obShift);
            }
         }
         
         upperFractal.isCrossed = true;
         bullMsCount++;
         orderState = 1;
         
         Print("Bullish ", structureType, " detected at ", upperFractal.value);
      }
   }
}

//+------------------------------------------------------------------+
//| Check for bearish structure break                                 |
//+------------------------------------------------------------------+
void CheckBearishBreak() {
   if(lowerFractal.value > 0 && !lowerFractal.isCrossed) {
      double currentClose = iClose(_Symbol, PERIOD_CURRENT, 1);
      double prevClose = iClose(_Symbol, PERIOD_CURRENT, 2);
      
      if(currentClose < lowerFractal.value && prevClose >= lowerFractal.value) {
         datetime currentTime = iTime(_Symbol, PERIOD_CURRENT, 1);
         
         // Draw structure line
         string lineName = "MS_Bear_" + TimeToString(currentTime);
         
         if(ShowBearish) {
            ObjectCreate(0, lineName, OBJ_TREND, 0, lowerFractal.time, 
                        lowerFractal.value, currentTime, lowerFractal.value);
            ObjectSetInteger(0, lineName, OBJPROP_COLOR, BearishColor);
            ObjectSetInteger(0, lineName, OBJPROP_WIDTH, 2);
            ObjectSetInteger(0, lineName, OBJPROP_RAY_RIGHT, false);
            ObjectSetInteger(0, lineName, OBJPROP_BACK, true);
         }
         
         // Determine structure type
         string structureType = (orderState == 1) ? "ChoCH" : "BOS";
         string labelName = "MS_Label_" + TimeToString(currentTime);
         
         if(ShowBearish) {
            datetime midTime = lowerFractal.time + (currentTime - lowerFractal.time) / 2;
            ObjectCreate(0, labelName, OBJ_TEXT, 0, midTime, lowerFractal.value);
            ObjectSetString(0, labelName, OBJPROP_TEXT, structureType);
            ObjectSetInteger(0, labelName, OBJPROP_COLOR, BearishColor);
            ObjectSetInteger(0, labelName, OBJPROP_FONTSIZE, 9);
            ObjectSetInteger(0, labelName, OBJPROP_ANCHOR, ANCHOR_UPPER);
         }
         
         // Set resistance level
         if(ShowResistance) {
            SetResistanceLevel(lowerFractal.location);
         }
         
         // Create Supply OB (last bullish candle before break)
         if(ShowOrderBlocks) {
            int obShift = FindNearestBullishBefore(1, OBLookback);
            if(obShift > 1) {
               AddOrderBlock(false, obShift);
            }
         }
         
         lowerFractal.isCrossed = true;
         bearMsCount++;
         orderState = -1;
         
         Print("Bearish ", structureType, " detected at ", lowerFractal.value);
      }
   }
}

//+------------------------------------------------------------------+
//| Set support level                                                 |
//+------------------------------------------------------------------+
void SetSupportLevel(int fractalShift) {
   double minLow = iLow(_Symbol, PERIOD_CURRENT, 1);
   int minIndex = 1;
   
   for(int j = 2; j < fractalShift; j++) {
      double lowVal = iLow(_Symbol, PERIOD_CURRENT, j);
      if(lowVal < minLow) {
         minLow = lowVal;
         minIndex = j;
      }
   }
   
   supportLevel = minLow;
   brokenSupport = false;
   
   ObjectDelete(0, supportLineName);
   datetime minTime = iTime(_Symbol, PERIOD_CURRENT, minIndex);
   datetime currentTime = iTime(_Symbol, PERIOD_CURRENT, 0);
   
   ObjectCreate(0, supportLineName, OBJ_TREND, 0, minTime, minLow, 
                currentTime, minLow);
   ObjectSetInteger(0, supportLineName, OBJPROP_COLOR, SupportColor);
   ObjectSetInteger(0, supportLineName, OBJPROP_STYLE, STYLE_DASH);
   ObjectSetInteger(0, supportLineName, OBJPROP_RAY_RIGHT, true);
   ObjectSetInteger(0, supportLineName, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, supportLineName, OBJPROP_BACK, true);
}

//+------------------------------------------------------------------+
//| Set resistance level                                              |
//+------------------------------------------------------------------+
void SetResistanceLevel(int fractalShift) {
   double maxHigh = iHigh(_Symbol, PERIOD_CURRENT, 1);
   int maxIndex = 1;
   
   for(int j = 2; j < fractalShift; j++) {
      double highVal = iHigh(_Symbol, PERIOD_CURRENT, j);
      if(highVal > maxHigh) {
         maxHigh = highVal;
         maxIndex = j;
      }
   }
   
   resistanceLevel = maxHigh;
   brokenResistance = false;
   
   ObjectDelete(0, resistanceLineName);
   datetime maxTime = iTime(_Symbol, PERIOD_CURRENT, maxIndex);
   datetime currentTime = iTime(_Symbol, PERIOD_CURRENT, 0);
   
   ObjectCreate(0, resistanceLineName, OBJ_TREND, 0, maxTime, maxHigh, 
                currentTime, maxHigh);
   ObjectSetInteger(0, resistanceLineName, OBJPROP_COLOR, ResistanceColor);
   ObjectSetInteger(0, resistanceLineName, OBJPROP_STYLE, STYLE_DASH);
   ObjectSetInteger(0, resistanceLineName, OBJPROP_RAY_RIGHT, true);
   ObjectSetInteger(0, resistanceLineName, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, resistanceLineName, OBJPROP_BACK, true);
}

//+------------------------------------------------------------------+
//| Update support/resistance levels                                  |
//+------------------------------------------------------------------+
void UpdateSupportResistanceLevels() {
   double currentClose = iClose(_Symbol, PERIOD_CURRENT, 1);
   double prevClose = iClose(_Symbol, PERIOD_CURRENT, 2);
   
   // Check support break
   if(ShowSupport && supportLevel > 0 && !brokenSupport) {
      if(currentClose < supportLevel && prevClose >= supportLevel) {
         brokenSupport = true;
         
         // Draw breakout marker
         string markerName = "SUP_BREAK_" + TimeToString(TimeCurrent());
         datetime markerTime = iTime(_Symbol, PERIOD_CURRENT, 1);
         double markerPrice = iHigh(_Symbol, PERIOD_CURRENT, 1);
         ObjectCreate(0, markerName, OBJ_ARROW, 0, markerTime, markerPrice);
         ObjectSetInteger(0, markerName, OBJPROP_ARROWCODE, 159);
         ObjectSetInteger(0, markerName, OBJPROP_COLOR, BearishColor);
         ObjectSetInteger(0, markerName, OBJPROP_WIDTH, 3);
         
         Print("Support level broken at ", supportLevel);
      }
   }
   
   // Check resistance break
   if(ShowResistance && resistanceLevel > 0 && !brokenResistance) {
      if(currentClose > resistanceLevel && prevClose <= resistanceLevel) {
         brokenResistance = true;
         
         // Draw breakout marker
         string markerName = "RES_BREAK_" + TimeToString(TimeCurrent());
         datetime markerTime = iTime(_Symbol, PERIOD_CURRENT, 1);
         double markerPrice = iLow(_Symbol, PERIOD_CURRENT, 1);
         ObjectCreate(0, markerName, OBJ_ARROW, 0, markerTime, markerPrice);
         ObjectSetInteger(0, markerName, OBJPROP_ARROWCODE, 159);
         ObjectSetInteger(0, markerName, OBJPROP_COLOR, BullishColor);
         ObjectSetInteger(0, markerName, OBJPROP_WIDTH, 3);
         
         Print("Resistance level broken at ", resistanceLevel);
      }
   }
}

//+------------------------------------------------------------------+
//| Update dashboard                                                  |
//+------------------------------------------------------------------+
void UpdateDashboard() {
   double bullPct = (bullFractalCount > 0) ? (double)bullMsCount / bullFractalCount * 100 : 0;
   double bearPct = (bearFractalCount > 0) ? (double)bearMsCount / bearFractalCount * 100 : 0;
   
   string trend = orderState == 1 ? "BULLISH" : orderState == -1 ? "BEARISH" : "NEUTRAL";
   
   string info = "\n=== MARKET STRUCTURE ===\n";
   info += "Current Trend: " + trend + "\n";
   info += "----------------------------\n";
   info += StringFormat("Bullish Structures: %.1f%%\n", bullPct);
   info += StringFormat("Bearish Structures: %.1f%%\n", bearPct);
   info += "----------------------------\n";
   info += "Total Structures: " + IntegerToString(bullMsCount + bearMsCount) + "\n";
   info += "Bullish: " + IntegerToString(bullMsCount) + " | Bearish: " + IntegerToString(bearMsCount) + "\n";
   
   if(ShowSupport && supportLevel > 0) {
      info += StringFormat("Support: %.5f%s\n", supportLevel, brokenSupport ? " (Broken)" : "");
   }
   if(ShowResistance && resistanceLevel > 0) {
      info += StringFormat("Resistance: %.5f%s\n", resistanceLevel, brokenResistance ? " (Broken)" : "");
   }
   
   // OB summary
   if(ShowOrderBlocks) {
      int act=0;
      for(int i=0;i<ArraySize(orderBlocks);i++) if(orderBlocks[i].active) act++;
      info += StringFormat("Active OBs: %d/%d\n", act, ArraySize(orderBlocks));
   }
   
   Comment(info);
}

//+------------------------------------------------------------------+
//| OB helpers                                                        |
//+------------------------------------------------------------------+
int FindNearestBearishBefore(int startShift, int maxLookback) {
   // Search from startShift+1 backwards for the nearest bearish candle (Close<Open)
   int maxShift = MathMin(iBars(_Symbol, PERIOD_CURRENT)-1, startShift + maxLookback);
   for(int s = startShift + 1; s <= maxShift; s++) {
      double o = iOpen(_Symbol, PERIOD_CURRENT, s);
      double c = iClose(_Symbol, PERIOD_CURRENT, s);
      if(c < o)
         return s;
   }
   return -1;
}

int FindNearestBullishBefore(int startShift, int maxLookback) {
   // Search from startShift+1 backwards for the nearest bullish candle (Close>Open)
   int maxShift = MathMin(iBars(_Symbol, PERIOD_CURRENT)-1, startShift + maxLookback);
   for(int s = startShift + 1; s <= maxShift; s++) {
      double o = iOpen(_Symbol, PERIOD_CURRENT, s);
      double c = iClose(_Symbol, PERIOD_CURRENT, s);
      if(c > o)
         return s;
   }
   return -1;
}

void AddOrderBlock(bool isDemand, int candleShift) {
   if(!ShowOrderBlocks) return;
   if(candleShift < 1) return;
   
   datetime t1 = iTime(_Symbol, PERIOD_CURRENT, candleShift);
   datetime t2 = iTime(_Symbol, PERIOD_CURRENT, 0);
   
   double prox, dist;
   if(isDemand) {
      // Refine OFF: demand proximal=high, distal=low of the OB candle
      prox = iHigh(_Symbol, PERIOD_CURRENT, candleShift);
      dist = iLow(_Symbol, PERIOD_CURRENT, candleShift);
   } else {
      // Refine OFF: supply proximal=low, distal=high of the OB candle
      prox = iLow(_Symbol, PERIOD_CURRENT, candleShift);
      dist = iHigh(_Symbol, PERIOD_CURRENT, candleShift);
   }
   
   // Ensure upper/lower for rectangle
   double upper = MathMax(prox, dist);
   double lower = MathMin(prox, dist);
   
   string base = StringFormat("MS_OB_%s_%s", isDemand?"Dem":"Sup", TimeToString(t1, TIME_DATE|TIME_SECONDS));
   string rectName = base;
   string labelName = base + "_L";
   
   // Create rectangle zone
   if(!ObjectCreate(0, rectName, OBJ_RECTANGLE, 0, t1, upper, t2, lower)) {
      Print("Failed to create OB rectangle: ", rectName, " err=", GetLastError());
      ResetLastError();
   } else {
      ObjectSetInteger(0, rectName, OBJPROP_BACK, true);
      ObjectSetInteger(0, rectName, OBJPROP_COLOR, isDemand?DemandColor:SupplyColor);
      ObjectSetInteger(0, rectName, OBJPROP_WIDTH, 1);
      // Try to fill if supported
      ObjectSetInteger(0, rectName, OBJPROP_FILL, true);
   }
   
   // Create minimal label
   if(ShowOBLabels) {
      double labelPrice = isDemand ? upper : lower; // put text near proximal side visually
      if(!ObjectCreate(0, labelName, OBJ_TEXT, 0, t1, labelPrice)) {
         Print("Failed to create OB label: ", labelName, " err=", GetLastError());
         ResetLastError();
      } else {
         ObjectSetString(0, labelName, OBJPROP_TEXT, isDemand?"Demand OB":"Supply OB");
         ObjectSetInteger(0, labelName, OBJPROP_COLOR, isDemand?DemandColor:SupplyColor);
         ObjectSetInteger(0, labelName, OBJPROP_FONTSIZE, OBLabelFontSize);
         ObjectSetInteger(0, labelName, OBJPROP_ANCHOR, isDemand?ANCHOR_UPPER:ANCHOR_LOWER);
         ObjectSetInteger(0, labelName, OBJPROP_BACK, true);
      }
   }
   
   // Store
   int n = ArraySize(orderBlocks);
   ArrayResize(orderBlocks, n+1);
   orderBlocks[n].isDemand = isDemand;
   orderBlocks[n].startTime = t1;
   orderBlocks[n].endTime = t2;
   orderBlocks[n].proximal = prox;
   orderBlocks[n].distal = dist;
   orderBlocks[n].sourceShift = candleShift;
   orderBlocks[n].active = true;
   orderBlocks[n].rectName = rectName;
   orderBlocks[n].labelName = labelName;
   
   TrimOrderBlocksIfNeeded();
}

void UpdateOrderBlocks() {
   int n = ArraySize(orderBlocks);
   if(n==0) return;
   
   datetime nowT = iTime(_Symbol, PERIOD_CURRENT, 0);
   double lastClose = iClose(_Symbol, PERIOD_CURRENT, 1);
   
   for(int i=0;i<n;i++) {
      // Skip if already removed
      if(orderBlocks[i].rectName=="" ) continue;
      
      // Extend to right
      if(ExtendOBRight) {
         // keep prices fixed
         double upper = MathMax(orderBlocks[i].proximal, orderBlocks[i].distal);
         double lower = MathMin(orderBlocks[i].proximal, orderBlocks[i].distal);
         
         ObjectSetInteger(0, orderBlocks[i].rectName, OBJPROP_TIME, 1, nowT);
         ObjectSetDouble(0, orderBlocks[i].rectName, OBJPROP_PRICE, 0, upper);
         ObjectSetDouble(0, orderBlocks[i].rectName, OBJPROP_PRICE, 1, lower);
      }
      
      // Invalidation check (close beyond distal)
      if(orderBlocks[i].active) {
         if(orderBlocks[i].isDemand) {
            if(lastClose < orderBlocks[i].distal) {
               orderBlocks[i].active = false;
               if(RemoveInvalidatedOB) {
                  ObjectDelete(0, orderBlocks[i].rectName);
                  if(ShowOBLabels) ObjectDelete(0, orderBlocks[i].labelName);
                  orderBlocks[i].rectName = "";
                  orderBlocks[i].labelName = "";
               }
            }
         } else { // supply
            if(lastClose > orderBlocks[i].distal) {
               orderBlocks[i].active = false;
               if(RemoveInvalidatedOB) {
                  ObjectDelete(0, orderBlocks[i].rectName);
                  if(ShowOBLabels) ObjectDelete(0, orderBlocks[i].labelName);
                  orderBlocks[i].rectName = "";
                  orderBlocks[i].labelName = "";
               }
            }
         }
      }
   }
}

void TrimOrderBlocksIfNeeded() {
   // Keep only last MaxOrderBlocks zones (by startTime)
   if(ArraySize(orderBlocks) <= MaxOrderBlocks) return;
   
   // Find the oldest (min startTime)
   int oldestIdx = -1;
   datetime oldestTime = LONG_MAX;
   for(int i=0;i<ArraySize(orderBlocks);i++) {
      if(orderBlocks[i].rectName=="") continue; // already removed
      if(orderBlocks[i].startTime < oldestTime) { oldestTime = orderBlocks[i].startTime; oldestIdx = i; }
   }
   if(oldestIdx>=0) {
      ObjectDelete(0, orderBlocks[oldestIdx].rectName);
      if(ShowOBLabels) ObjectDelete(0, orderBlocks[oldestIdx].labelName);
      // Mark as removed and compact array (optional)
      // Compact for simplicity
      DeleteOrderBlockByIndex(oldestIdx);
   }
}

void DeleteOrderBlockByIndex(int idx) {
   int n = ArraySize(orderBlocks);
   if(idx<0 || idx>=n) return;
   
   // Shift left
   for(int i=idx; i<n-1; i++) orderBlocks[i] = orderBlocks[i+1];
   ArrayResize(orderBlocks, n-1);
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
