/**
 * @description : Trigger Action on SalesOrder__c (before insert, before update). Whoever creates the Sales Order
 *                (SAP /Order/, /OrderLifeCycle/, /invoice/ or the Salesforce path), fills the common Order details
 *                that are still blank and links the Order. Values already set (e.g. sent by SAP) are kept.
 *                Order match: Order link, else the Order with the same SO number, else the Opportunity's only Order.
 */
public without sharing class SalesOrderFillFromOrder implements TriggerAction.BeforeInsert, TriggerAction.BeforeUpdate,
    TriggerAction.AfterInsert, TriggerAction.AfterUpdate {

    public void beforeInsert(List<SObject> newList) {
        fill((List<SalesOrder__c>) newList);
        fillSdCategory((List<SalesOrder__c>) newList);
    }

    public void beforeUpdate(List<SObject> newList, List<SObject> oldList) {
        fill((List<SalesOrder__c>) newList);
        fillSdCategory((List<SalesOrder__c>) newList);
    }

    public void afterInsert(List<SObject> newList) {
        linkOrders((List<SalesOrder__c>) newList);
        createLineItems((List<SalesOrder__c>) newList);
    }

    public void afterUpdate(List<SObject> newList, List<SObject> oldList) {
        linkOrders((List<SalesOrder__c>) newList);
        createLineItems((List<SalesOrder__c>) newList);
    }

    // Line fields filled from Salesforce (Order line, Product, Order, Dispatch); existing values are never overwritten.
    private static final List<String> LINE_FILL_FIELDS = new List<String>{
        'Product__c', 'Material__c', 'Item_Description__c', 'Order_Quantity__c', 'Amount__c', 'Customer_Delivery_Date__c',
        'Delivery_Date__c', 'Item_Status__c', 'Plant__c', 'Storage_Location__c', 'Quality_Level__c',
        'Opportunity_Line_Item__c', 'SD_Document_Category__c', 'Sales_Document_Type__c', 'SAP_Created_date__c'
    };

    // One Sales Order line per Order line sent to SAP (all lines if none is marked as sent). A Sales Order without lines gets them all; existing lines with the same
    // SO_Unique_Value__c (SAP-created, or orphaned by a deleted Sales Order) get only their blank fields filled and are
    // re-linked. Failures are logged, never block the save.
    private static void createLineItems(List<SalesOrder__c> sos) {
        Map<Id, SalesOrder__c> soById = new Map<Id, SalesOrder__c>();
        Set<Id> orderIds = new Set<Id>();
        for (SalesOrder__c so : sos) {
            if (so.Order_Id__c != null && String.isNotBlank(so.SALES_ORDER__c)) {
                soById.put(so.Id, so);
                orderIds.add(so.Order_Id__c);
            }
        }
        if (soById.isEmpty()) {
            return;
        }
        Map<Id, List<Order_Line_Item__c>> linesByOrderId = new Map<Id, List<Order_Line_Item__c>>();
        for (Order_Line_Item__c oli : [SELECT Order__c, Material__c, Quantity__c, Item_Status__c, Plant__c, Customer_Delivery_Date__c, Opportunity_Line_Item__c,
                                              Amount__c, Storage_Location__c, Quality_Level__c, Material__r.ProductCode, Material__r.Name, Sent_to_SAP__c
                                       FROM Order_Line_Item__c WHERE Order__c IN :orderIds
                                       WITH SYSTEM_MODE ORDER BY CreatedDate, Id]) {
            if (!linesByOrderId.containsKey(oli.Order__c)) {
                linesByOrderId.put(oli.Order__c, new List<Order_Line_Item__c>());
            }
            linesByOrderId.get(oli.Order__c).add(oli);
        }
        for (Id orderId : new Set<Id>(linesByOrderId.keySet())) {
            List<Order_Line_Item__c> sent = new List<Order_Line_Item__c>();
            for (Order_Line_Item__c oli : linesByOrderId.get(orderId)) {
                if (oli.Sent_to_SAP__c) {
                    sent.add(oli);
                }
            }
            if (!sent.isEmpty()) {
                linesByOrderId.put(orderId, sent);
            }
        }
        List<SalesOrder_Line_Item__c> items = new List<SalesOrder_Line_Item__c>();
        Map<Id, Integer> itemCountBySo = new Map<Id, Integer>();
        Set<String> keys = new Set<String>();
        for (SalesOrder__c so : soById.values()) {
            if (linesByOrderId.containsKey(so.Order_Id__c)) {
                List<SalesOrder_Line_Item__c> soItems = SalesOrderHandler.lineItemsFor(so, linesByOrderId.get(so.Order_Id__c));
                items.addAll(soItems);
                itemCountBySo.put(so.Id, soItems.size());
            }
        }
        if (items.isEmpty()) {
            return;
        }
        for (SalesOrder_Line_Item__c item : items) {
            keys.add(item.SO_Unique_Value__c);
        }

        Set<Id> soIds = soById.keySet();
        Map<String, SalesOrder_Line_Item__c> existingByKey = new Map<String, SalesOrder_Line_Item__c>();
        Set<Id> soIdsWithLines = new Set<Id>();
        for (SalesOrder_Line_Item__c line : (List<SalesOrder_Line_Item__c>) Database.query(
                'SELECT Id, SalesOrder__c, SO_Unique_Value__c, ' + String.join(LINE_FILL_FIELDS, ', ')
                + ' FROM SalesOrder_Line_Item__c WHERE SO_Unique_Value__c IN :keys OR SalesOrder__c IN :soIds',
                AccessLevel.SYSTEM_MODE)) {
            if (line.SO_Unique_Value__c != null) {
                existingByKey.put(line.SO_Unique_Value__c, line);
            }
            if (line.SalesOrder__c != null && soIds.contains(line.SalesOrder__c)) {
                soIdsWithLines.add(line.SalesOrder__c);
            }
        }

        // Latest Dispatch Delivery Date per line; a header-only Dispatch counts for its Sales Order's only line.
        Map<Id, Date> dispatchDateByLine = new Map<Id, Date>();
        Map<Id, Date> dispatchDateBySo = new Map<Id, Date>();
        for (Dispatch__c d : [SELECT SalesOrder__c, SalesOrder_Line_Item__c, Delivery_Date_PGI__c FROM Dispatch__c
                              WHERE SalesOrder__c IN :soIds AND Delivery_Date_PGI__c != null WITH SYSTEM_MODE]) {
            Map<Id, Date> target = d.SalesOrder_Line_Item__c != null ? dispatchDateByLine : dispatchDateBySo;
            Id key = d.SalesOrder_Line_Item__c != null ? d.SalesOrder_Line_Item__c : d.SalesOrder__c;
            if (!target.containsKey(key) || target.get(key) < d.Delivery_Date_PGI__c) {
                target.put(key, d.Delivery_Date_PGI__c);
            }
        }

        List<SalesOrder_Line_Item__c> toSave = new List<SalesOrder_Line_Item__c>();
        List<Id> soIdForSave = new List<Id>();
        for (SalesOrder_Line_Item__c item : items) {
            SalesOrder_Line_Item__c existing = existingByKey.get(item.SO_Unique_Value__c);
            Date dispatchDate = existing == null ? null : dispatchDateByLine.get(existing.Id);
            if (dispatchDate == null && itemCountBySo.get(item.SalesOrder__c) == 1) {
                dispatchDate = dispatchDateBySo.get(item.SalesOrder__c);
            }
            item.Delivery_Date__c = dispatchDate;

            if (existing == null) {
                // A Sales Order that already has lines under other keys is left alone, so lines are never duplicated.
                if (!soIdsWithLines.contains(item.SalesOrder__c)) {
                    toSave.add(item);
                    soIdForSave.add(item.SalesOrder__c);
                }
                continue;
            }
            SalesOrder_Line_Item__c upd = new SalesOrder_Line_Item__c(Id = existing.Id);
            Boolean changed = false;
            if (existing.SalesOrder__c == null) {
                upd.SalesOrder__c = item.SalesOrder__c;
                changed = true;
            }
            for (String f : LINE_FILL_FIELDS) {
                if (existing.get(f) == null && item.get(f) != null) {
                    upd.put(f, item.get(f));
                    changed = true;
                }
            }
            if (changed) {
                toSave.add(upd);
                soIdForSave.add(item.SalesOrder__c);
            }
        }
        if (toSave.isEmpty()) {
            return;
        }

        List<Error_Log__c> logs = new List<Error_Log__c>();
        List<Database.UpsertResult> results = Database.upsert(toSave, false, AccessLevel.SYSTEM_MODE);
        // Stamp the SO number on each Opportunity Product whose Sales Order line link was saved.
        Map<Id, OpportunityLineItem> oppLinesToStamp = new Map<Id, OpportunityLineItem>();
        for (Integer i = 0; i < results.size(); i++) {
            SalesOrder__c so = soById.get(soIdForSave[i]);
            if (!results[i].isSuccess()) {
                logs.add(ExceptionLogger.logError('SalesOrderFillFromOrder', 'createLineItems', 'SalesOrderLineItemError',
                    String.valueOf(so.Order_Id__c), String.valueOf(results[i].getErrors()[0].getMessage()).left(255), true));
            } else if (toSave[i].Opportunity_Line_Item__c != null) {
                oppLinesToStamp.put(toSave[i].Opportunity_Line_Item__c, new OpportunityLineItem(
                    Id = toSave[i].Opportunity_Line_Item__c, SO_Reference_Id__c = so.SALES_ORDER__c));
            }
        }
        if (!oppLinesToStamp.isEmpty()) {
            List<OpportunityLineItem> stamps = oppLinesToStamp.values();
            List<Database.SaveResult> stampResults = Database.update(stamps, false, AccessLevel.SYSTEM_MODE);
            for (Integer i = 0; i < stampResults.size(); i++) {
                if (!stampResults[i].isSuccess()) {
                    logs.add(ExceptionLogger.logError('SalesOrderFillFromOrder', 'createLineItems', 'OppLineItemSoRefError',
                        String.valueOf(stamps[i].Id), String.valueOf(stampResults[i].getErrors()[0].getMessage()).left(255), true));
                }
            }
        }
        if (!logs.isEmpty()) {
            try {
                ExceptionLogger.logErrorList(logs);
            } catch (Exception ignore) {
                // logging must never fail the Sales Order save
            }
        }
    }

    // Sets the Order's Sales Order lookup to its first Sales Order (SAP creates one per item); a linked Order is kept.
    // A failed Order update is logged and never blocks the Sales Order save.
    private static void linkOrders(List<SalesOrder__c> sos) {
        Map<Id, Id> soIdByOrderId = new Map<Id, Id>();
        for (SalesOrder__c so : sos) {
            if (so.Order_Id__c != null && !soIdByOrderId.containsKey(so.Order_Id__c)) {
                soIdByOrderId.put(so.Order_Id__c, so.Id);
            }
        }
        if (soIdByOrderId.isEmpty()) {
            return;
        }
        List<Order__c> toUpdate = new List<Order__c>();
        for (Order__c ord : [SELECT Id FROM Order__c WHERE Id IN :soIdByOrderId.keySet() AND Sales_Order__c = null WITH SYSTEM_MODE]) {
            toUpdate.add(new Order__c(Id = ord.Id, Sales_Order__c = soIdByOrderId.get(ord.Id)));
        }
        if (toUpdate.isEmpty()) {
            return;
        }
        List<Error_Log__c> logs = new List<Error_Log__c>();
        List<Database.SaveResult> results = Database.update(toUpdate, false, AccessLevel.SYSTEM_MODE);
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                logs.add(ExceptionLogger.logError('SalesOrderFillFromOrder', 'linkOrders', 'OrderLinkError',
                    String.valueOf(toUpdate[i].Id), String.valueOf(results[i].getErrors()[0].getMessage()).left(255), true));
            }
        }
        if (!logs.isEmpty()) {
            try {
                ExceptionLogger.logErrorList(logs);
            } catch (Exception ignore) {
                // logging must never fail the Sales Order save
            }
        }
    }

    // No Order to take it from: the Sales Order's own Order Type decides the SD Document Category.
    private static void fillSdCategory(List<SalesOrder__c> sos) {
        for (SalesOrder__c so : sos) {
            if (so.SD_Document_Category__c == null && String.isNotBlank(so.Order_Type__c)) {
                so.SD_Document_Category__c = SalesOrderHandler.sdDocumentCategory(so.Order_Type__c);
            }
        }
    }

    private static void fill(List<SalesOrder__c> sos) {
        Set<Id> orderIds = new Set<Id>();
        Set<String> soNumbers = new Set<String>();
        Set<Id> oppIds = new Set<Id>();
        for (SalesOrder__c so : sos) {
            if (so.Order_Id__c != null) {
                orderIds.add(so.Order_Id__c);
                continue;
            }
            if (String.isNotBlank(so.SALES_ORDER__c)) {
                soNumbers.add(so.SALES_ORDER__c);
            }
            if (so.Opportunity__c != null) {
                oppIds.add(so.Opportunity__c);
            }
        }
        if (orderIds.isEmpty() && soNumbers.isEmpty() && oppIds.isEmpty()) {
            return;
        }

        // System mode: the SAP integration user may not share the Order's visibility.
        String query = 'SELECT ' + SalesOrderHandler.orderFieldsForQuery() + ' FROM Order__c'
            + ' WHERE Id IN :orderIds OR SO_Reference_Id__c IN :soNumbers OR Opportunity__c IN :oppIds';
        Map<Id, Order__c> byId = new Map<Id, Order__c>();
        Map<String, Order__c> bySoNumber = new Map<String, Order__c>();
        Map<Id, List<Order__c>> byOpp = new Map<Id, List<Order__c>>();
        for (Order__c ord : (List<Order__c>) Database.query(query, AccessLevel.SYSTEM_MODE)) {
            byId.put(ord.Id, ord);
            if (String.isNotBlank(ord.SO_Reference_Id__c)) {
                bySoNumber.put(ord.SO_Reference_Id__c, ord);
            }
            if (ord.Opportunity__c != null) {
                if (!byOpp.containsKey(ord.Opportunity__c)) {
                    byOpp.put(ord.Opportunity__c, new List<Order__c>());
                }
                byOpp.get(ord.Opportunity__c).add(ord);
            }
        }

        for (SalesOrder__c so : sos) {
            Order__c ord;
            if (so.Order_Id__c != null) {
                ord = byId.get(so.Order_Id__c);
            } else if (bySoNumber.containsKey(so.SALES_ORDER__c)) {
                ord = bySoNumber.get(so.SALES_ORDER__c);
            } else if (byOpp.get(so.Opportunity__c)?.size() == 1) {
                // Only when unambiguous: an Opportunity with several Orders cannot tell which one this is.
                ord = byOpp.get(so.Opportunity__c)[0];
            }
            if (ord == null) {
                continue;
            }
            so.Order_Id__c = ord.Id;
            SalesOrderHandler.copyOrderDetails(so, ord, true);
        }
    }
}