public class OpportunityToOrderHandler implements TriggerAction.AfterUpdate{

    public static void afterUpdate(List<Opportunity> newOpps, List<Opportunity> oldOpps){
        Map<Id,Opportunity> oldOppsMap = new Map<Id, Opportunity>(oldOpps);
        handleOpportunityUpdate(newOpps,oldOppsMap);
    }


    public static void handleOpportunityUpdate(List<Opportunity> newOpps, Map<Id, Opportunity> oldOppsMap) {
        Map<Id, Opportunity> updatedOpps = new Map<Id, Opportunity>();

        for (Opportunity opp : newOpps) {
            Opportunity oldOpp = oldOppsMap.get(opp.Id);

            if (opp.StageName == 'Closed Won' && oldOpp.StageName != 'Closed Won') {
                updatedOpps.put(opp.Id, opp);
            }
        }

        if (!updatedOpps.isEmpty()) {
            createOrdersFromOpportunities(updatedOpps);
        }
    }

        // Order__c.LoB__c is restricted to the codes (CP/PH/FB/LS); old full names map to the code.
        private static final Map<String, String> LOB_NORMALIZE = new Map<String, String>{
            'Cosmetic & Perfume'      => 'CP',
            'Pharma'                  => 'PH',
            'Food & Beverages'        => 'FB',
            'Liquor Specialty'        => 'LS',
            'Cosmetic & Perfume (CP)' => 'CP',
            'Pharma (PH)'             => 'PH',
            'Food & Beverages (FB)'   => 'FB',
            'Liquor/Specialty (LS)'   => 'LS'
        };

        private static final Set<String> VALID_LOB = new Set<String>{ 'CP', 'PH', 'FB', 'LS' };

        private static String normalizeLob(String val) {
            if (val == null) return val;
            String trimmed = val.trim();
            if (VALID_LOB.contains(trimmed)) return trimmed;
            if (LOB_NORMALIZE.containsKey(trimmed)) return LOB_NORMALIZE.get(trimmed);
            return trimmed;
        }

        private static void createOrdersFromOpportunities(Map<Id, Opportunity> triggerOpps) {
            List<Order__c> orders = new List<Order__c>();
            Map<Id, List<Order_Line_Item__c>> oppToOLIMap = new Map<Id, List<Order_Line_Item__c>>();
            Map<Integer, Id> orderIndexToOppId = new Map<Integer, Id>();

            List<Opportunity> opps = [
                SELECT Id, Opportunity_Id__c, Name, CloseDate,Account.Id,Order_Type__c,CurrencyIsoCode, Sales_Org__c,LoB__c, Purchase_Order_Type__c, Sold_to_Party__c, Ship_to_Party__c, Bill_to_Party__c, Inco_Terms__c, Inco_Location__c, Payment_Terms__c,PO_Date__c,PO_Number__c, Distributor_Channel_SAP__c, Division__c, Sales_Office__c, Sales_Group__c,
                (SELECT Id, IsSyncing, Ship_To_Party__c, Bill_To_Party__c, BillingAddress,ShippingAddress,BillingCity,BillingCountry,BillingGeocodeAccuracy,BillingLatitude,BillingLongitude,BillingPostalCode,BillingState,BillingStreet,
                 ShippingCity,ShippingCountry,ShippingGeocodeAccuracy,ShippingLatitude,ShippingLongitude,ShippingPostalCode,ShippingState,ShippingStreet,(SELECT Id, OpportunityLineItemId, Product2.Id, Product2.Name, Product2.ProductCode, Plant__c, ServiceDate, Cost_Price__c, Quantity, Is_Primary__c,Sort__c, Storage_location__c, CurrencyIsoCode
                 FROM QuoteLineItems ORDER BY Is_Primary__c DESC, Quantity ASC)
                 FROM Quotes WHERE IsSyncing = true),
                (SELECT Id, Product2Id, Product2.Name, Product2.ProductCode, Plant__c, ServiceDate, Cost_Price__c, Quantity, Sort__c FROM OpportunityLineItems)
                FROM Opportunity
                WHERE Id IN :triggerOpps.keySet()
            ];

            Map<String, Schema.RecordTypeInfo> recordTypeInfos = Schema.SObjectType.Order__c.getRecordTypeInfosByName();

            for (Opportunity opp : opps) {
                Schema.RecordTypeInfo rtInfo = recordTypeInfos.get(opp.Purchase_Order_Type__c);
                if (rtInfo == null) {
                    Opportunity triggerOpp = triggerOpps.get(opp.Id);
                    if (triggerOpp != null) {
                        triggerOpp.addError('No matching Order record type found for Purchase Order Type: ' + opp.Purchase_Order_Type__c);
                    }
                    continue;
                }

                Quote syncingQuote = null;
                for (Quote q : opp.Quotes) {
                    if (q.IsSyncing) {
                        syncingQuote = q;
                        break;
                    }
                }

                Order__c order = new Order__c(
                    RecordTypeId = rtInfo.getRecordTypeId(),
                    Opportunity__c = opp.Id,
                    Name = opp.Name,
                    Sold_to_Party__c = opp.Sold_to_Party__c,
                    Ship_to_Party__c = syncingQuote != null && syncingQuote.Ship_To_Party__c != null
                        ? syncingQuote.Ship_To_Party__c : opp.Ship_to_Party__c,
                    Inco_Terms__c = opp.Inco_Terms__c,
                    Inco_Location__c = opp.Inco_Location__c,
                    Payment_Term__c = opp.Payment_Terms__c,
                    Distribution_Channel__c = opp.Distributor_Channel_SAP__c,
                    Order_Type__c = opp.Order_Type__c,
                    Sales_Org__c = opp.Sales_Org__c,
                    Account__c = opp.Account.Id,
                    LoB__c = normalizeLob(opp.LoB__c),
                    Division__c = opp.Division__c,
                    Bill_to_Party__c = syncingQuote != null && syncingQuote.Bill_To_Party__c != null
                        ? syncingQuote.Bill_To_Party__c : opp.Bill_to_Party__c,
                    Sales_Office__c = opp.Sales_Office__c,
                    Sales_Group__c = opp.Sales_Group__c,
                    CurrencyIsoCode = opp.CurrencyIsoCode,
                    Status__c = 'Open',
                    Cust_ref_PO__c = opp.PO_Number__c,
                    Cust_ref_PODate__c = opp.PO_Date__c
                );
                orderIndexToOppId.put(orders.size(), opp.Id);
                orders.add(order);

                List<Order_Line_Item__c> orderLineItems = new List<Order_Line_Item__c>();
                Map<Id, QuoteLineItem> primaryQuoteLineItems = new Map<Id, QuoteLineItem>();

                for (Quote q : opp.Quotes) {
                    if (q.IsSyncing) {
                        for (QuoteLineItem oli : q.QuoteLineItems) {
                            if (oli.Is_Primary__c) {
                                primaryQuoteLineItems.put(oli.Product2.Id, oli);
                            }else if(primaryQuoteLineItems.containsKey(oli.Product2.Id) && primaryQuoteLineItems.get(oli.Product2.Id).is_Primary__c){
                                    continue;
                            }else if(primaryQuoteLineItems.containsKey(oli.Product2.Id)
                                     && !primaryQuoteLineItems.get(oli.Product2.Id).is_Primary__c
                                     && primaryQuoteLineItems.get(oli.Product2.Id).Quantity > oli.Quantity){
                                         primaryQuoteLineItems.put(oli.Product2.Id, oli);
                                     }else if(!primaryQuoteLineItems.containsKey(oli.Product2.Id)){
                                         primaryQuoteLineItems.put(oli.Product2.Id, oli);
                                     }else{
                                         continue;
                                     }
                        }
                    }
                }

                for (Id productId : primaryQuoteLineItems.keySet()) {
                    QuoteLineItem primaryQLI = primaryQuoteLineItems.get(productId);
                    Order_Line_Item__c oli = new Order_Line_Item__c(
                        Material__c = primaryQLI.Product2.Id,
                        Plant__c = primaryQLI.Plant__c,
                        Customer_Delivery_Date__c = primaryQLI.ServiceDate,
                        Amount__c = primaryQLI.Cost_Price__c,
                        Quantity__c = primaryQLI.Quantity,
                        Quality_Level__c = primaryQLI.Sort__c,
                        Opportunity_Line_Item__c = primaryQLI.OpportunityLineItemId,
                        Storage_Location__c = primaryQLI.Storage_location__c,
                        CurrencyIsoCode = primaryQLI.CurrencyIsoCode
                    );
                    orderLineItems.add(oli);
                }

                if (orderLineItems.isEmpty() && opp.OpportunityLineItems != null) {
                    for (OpportunityLineItem oppLi : opp.OpportunityLineItems) {
                        Order_Line_Item__c oli = new Order_Line_Item__c(
                            Material__c = oppLi.Product2Id,
                            Plant__c = oppLi.Plant__c,
                            Customer_Delivery_Date__c = oppLi.ServiceDate,
                            Amount__c = oppLi.Cost_Price__c,
                            Quantity__c = oppLi.Quantity,
                            Quality_Level__c = oppLi.Sort__c,
                            Opportunity_Line_Item__c = oppLi.Id,
                            CurrencyIsoCode = opp.CurrencyIsoCode
                        );
                        orderLineItems.add(oli);
                    }
                }

                oppToOLIMap.put(opp.Id, orderLineItems);
            }

            if (orders.isEmpty()) {
                return;
            }

            Map<Id, Id> oppIdToOrderMap = new Map<Id, Id>();
            Database.SaveResult[] srLst = Database.insert(orders, false);
            for (Integer i = 0; i < srLst.size(); i++) {
                if (srLst[i].isSuccess()) {
                    oppIdToOrderMap.put(orders.get(i).Opportunity__c, srLst[i].getId());
                } else {
                    Id oppId = orderIndexToOppId.get(i);
                    Opportunity triggerOpp = triggerOpps.get(oppId);
                    String errMsg = '';
                    for (Database.Error err : srLst[i].getErrors()) {
                        errMsg += err.getMessage() + '; ';
                    }
                    if (triggerOpp != null) {
                        triggerOpp.addError('Order creation failed: ' + errMsg);
                    }
                }
            }

            if (!oppIdToOrderMap.isEmpty()) {
                OppOrderDocSyncHandler.syncExistingDocsToOrders(oppIdToOrderMap);
            }

            List<Order_Line_Item__c> oliToInsert = new List<Order_Line_Item__c>();
            for (Id oppId : oppToOLIMap.keySet()) {
                Id orderId = oppIdToOrderMap.get(oppId);
                if (orderId == null) {
                    continue;
                }
                for (Order_Line_Item__c oli : oppToOLIMap.get(oppId)) {
                    oli.Order__c = orderId;
                    oliToInsert.add(oli);
                }
            }
            if (!oliToInsert.isEmpty()) {
                Database.SaveResult[] srLst1 = Database.insert(oliToInsert, false);
                for (Database.SaveResult sr : srLst1) {
                    if (!sr.isSuccess()) {
                        for (Database.Error err : sr.getErrors()) {
                            System.debug('Order Line Item insert error: ' + err.getMessage());
                        }
                    }
                }
            }
    }

        private class QuoteLineItemComparator implements Comparator<QuoteLineItem> {
            public Integer compare(QuoteLineItem qli1, QuoteLineItem qli2) {
                return Integer.valueOf(qli1.Quantity) - Integer.valueOf(qli2.Quantity);
            }
        }
}