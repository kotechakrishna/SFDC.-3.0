/*
SAP delivery lines (DEL_ITEMS) -> Dispatch__c, shared by OrderLifeCycleIntegration (POST /OrderLifeCycle)
and OrderInt (PATCH /Order). Fields come from FieldsMapping__c rows with Salesforce_Object__c = 'Dispatch'.
One Dispatch per delivery line: key DispatchUniqId__c = DELIVERY + DEL_ITEM, Name = DELIVERY.
The first message (delivery created) creates it; later ones (PGI, invoice, collection) update the same record.
*/
public inherited sharing class DispatchSync {

    public static Map<String, FieldsMapping__c> fieldMap() {
        Map<String, FieldsMapping__c> fm = new Map<String, FieldsMapping__c>();
        for (FieldsMapping__c m : [SELECT Data_Type__c, Salesforce_API_Name__c, SAP_Api_Name__c FROM FieldsMapping__c WHERE Salesforce_Object__c = 'Dispatch']) {
            fm.put(m.SAP_Api_Name__c, m);
        }
        return fm;
    }

    // Blank values and zero amounts are skipped, so a later message never wipes what an earlier one set.
    public static Dispatch__c fromSap(Map<String, Object> delMap, Map<String, FieldsMapping__c> fm) {
        Dispatch__c dispatch = new Dispatch__c();
        for (String key : delMap.keySet()) {
            Object val = delMap.get(key);
            String str = val == null ? '' : String.valueOf(val).trim();
            if (!fm.containsKey(key) || String.isBlank(str) || str.equalsIgnoreCase('null')) {
                continue;
            }
            String field = fm.get(key).Salesforce_API_Name__c;
            switch on fm.get(key).Data_Type__c {
                when 'Date' {
                    dispatch.put(field, Date.valueOf(str));
                }
                when 'Integer', 'Decimal', 'Currency' {
                    Decimal num = Decimal.valueOf(str);
                    if (num > 0) {
                        dispatch.put(field, num);
                    }
                }
                when else {
                    dispatch.put(field, str);
                }
            }
        }
        dispatch.DispatchUniqId__c = dispatch.DELIVERY__c + dispatch.DEL_ITEM__c;
        dispatch.Name = dispatch.DELIVERY__c;
        return dispatch;
    }

    // For PATCH /Order: reads DEL_ITEMS from the raw body (OrderUpdateWrapper drops them), links each Dispatch
    // to the SalesOrder__c with the same SO number and upserts. With no SalesOrder yet, the Dispatch is still
    // saved and gets linked by the next message.
    public static List<Database.UpsertResult> upsertFromOrders(String body) {
        Map<String, FieldsMapping__c> fm = fieldMap();
        Map<String, String> soByUniqId = new Map<String, String>();
        Map<String, Dispatch__c> byUniqId = new Map<String, Dispatch__c>();
        for (Object o : (List<Object>) JSON.deserializeUntyped(body)) {
            Map<String, Object> ord = (Map<String, Object>) o;
            for (Object i : asList(ord.get('ORDER_ITEMS'))) {
                Map<String, Object> item = (Map<String, Object>) i;
                String so = String.isNotBlank(String.valueOf(item.get('SALES_ORDER') ?? '')) ? String.valueOf(item.get('SALES_ORDER')) : String.valueOf(ord.get('SALES_ORDER') ?? '');
                for (Object d : asList(item.get('DEL_ITEMS'))) {
                    Dispatch__c dispatch = fromSap((Map<String, Object>) d, fm);
                    if (String.isBlank(dispatch.DELIVERY__c)) {
                        continue;
                    }
                    byUniqId.put(dispatch.DispatchUniqId__c, dispatch);
                    soByUniqId.put(dispatch.DispatchUniqId__c, so);
                }
            }
        }
        if (byUniqId.isEmpty()) {
            return new List<Database.UpsertResult>();
        }

        Map<String, SalesOrder__c> soMap = new Map<String, SalesOrder__c>();
        for (SalesOrder__c so : [SELECT Id, SALES_ORDER__c, OwnerId FROM SalesOrder__c WHERE SALES_ORDER__c IN :soByUniqId.values()]) {
            soMap.put(so.SALES_ORDER__c, so);
        }
        for (String uniqId : byUniqId.keySet()) {
            SalesOrder__c so = soMap.get(soByUniqId.get(uniqId));
            if (so != null) {
                byUniqId.get(uniqId).SalesOrder__c = so.Id;
                byUniqId.get(uniqId).OwnerId = so.OwnerId;
            }
        }
        return Database.upsert(byUniqId.values(), Dispatch__c.DispatchUniqId__c, false);
    }

    private static List<Object> asList(Object val) {
        return val instanceof List<Object> ? (List<Object>) val : new List<Object>();
    }
}