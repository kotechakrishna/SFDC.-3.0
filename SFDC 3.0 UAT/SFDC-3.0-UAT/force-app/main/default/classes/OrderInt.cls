/*
1st method : OrderInt.createRepeatOrder : repeat order
2nd Method : OrderInt.updateOrder : order update
*/
@RestResource(urlMapping='/Order/*')
global class OrderInt {

    private static Map<String, FieldsMapping__c> fieldMap = new Map<String, FieldsMapping__c>();
    private static Map<String, FieldsMapping__c> oliFieldMap = new Map<String, FieldsMapping__c>();

    /*2nd Method : OrderInt.updateOrder : order update */
    @HttpPatch
    global static void updateOrder() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;
        List<OrderUpdateWrapper.Order> requestBodyLst = new List<OrderUpdateWrapper.Order>();

        try {
            requestBodyLst = (List<OrderUpdateWrapper.Order>) JSON.deserialize(req.requestBody.toString(), List<OrderUpdateWrapper.Order>.class);
        } catch (Exception e) {
            System.debug('Error updating orders: ' + e.getMessage());
            res.statusCode = 400;
            res.responseBody = Blob.valueOf('Error updating orders: ' + e.getMessage());
            return;
        }

        List<OrderWrapper.OrderResponseWrapper> orderResponse = new List<OrderWrapper.OrderResponseWrapper>();
        try {
            Map<String, String> ordStatMap = new Map<String, String>();
            List<Order__C> oredrToUpsert = new List<Order__c>();

            for (FieldsMapping__c ordFieldsMapping : [SELECT Id, Data_Type__c, Salesforce_API_Name__c, SAP_Api_Name__c, Salesforce_Object__c FROM FieldsMapping__c WHERE Salesforce_Object__c IN ('Order','OrderLineItem')]) {
                switch on  ordFieldsMapping.Salesforce_Object__c{
                    when 'Order'{
                         fieldMap.put(ordFieldsMapping.SAP_Api_Name__c, ordFieldsMapping);
                    }
                    when 'OrderLineItem'{
                         oliFieldMap.put(ordFieldsMapping.SAP_Api_Name__c, ordFieldsMapping);
                    }
                }
            }

            Set<String> oppIdSet = new Set<String>();
            Set<String> conSOSet = new Set<String>();
            Map<String, String> soRefToOppIdMap = new Map<String, String>();
            Map<String, String> poRefToOppIdMap = new Map<String, String>();
            Map<String, Order__c> existSoRefToOrdMap = new Map<String, Order__c>();
            Map<String, Order__c> existPoRefToOrdMap = new Map<String, Order__c>();
            Set<String> poNumberDecSet = new Set<String>(); // PO is Text (same as UAT)
            Map<String, Order__c> oppIdToOrdSoMap = new Map<String, Order__c>();
            Map<String, Id> custCodetoAccId = new Map<String, Id>();
            Set<String> customerCodeSet = new Set<String>();
            Map<String,List<Order_Line_Item__c>> oliToSoMap = new Map<String,List<Order_Line_Item__c>>();


            // Resolve blank OPP_RECORDID from SALES_ORDER_OLD (repeat order with no Opp)
            Set<String> oldSoSet = new Set<String>();
            for (OrderUpdateWrapper.Order rb : requestBodyLst) {
                if (String.isBlank(rb.OPP_RECORDID) && rb.ORDER_ITEMS != null) {
                    for (OrderUpdateWrapper.ORDER_ITEMS item : rb.ORDER_ITEMS) {
                        if (String.isNotBlank(item.SALES_ORDER_OLD)) {
                            oldSoSet.add(item.SALES_ORDER_OLD);
                        }
                    }
                }
            }
            if (!oldSoSet.isEmpty()) {
                Map<String, Order__c> oldSoOrdMap = new Map<String, Order__c>();
                for (Order__c ord : [SELECT Id, SO_Reference_Id__c, Opportunity__c
                                     FROM Order__c
                                     WHERE SO_Reference_Id__c IN :oldSoSet
                                     AND isPrimary__c = true]) {
                    oldSoOrdMap.put(ord.SO_Reference_Id__c, ord);
                }
                for (OrderUpdateWrapper.Order rb : requestBodyLst) {
                    if (String.isBlank(rb.OPP_RECORDID) && rb.ORDER_ITEMS != null) {
                        for (OrderUpdateWrapper.ORDER_ITEMS item : rb.ORDER_ITEMS) {
                            if (String.isNotBlank(item.SALES_ORDER_OLD) && oldSoOrdMap.containsKey(item.SALES_ORDER_OLD)) {
                                rb.OPP_RECORDID = oldSoOrdMap.get(item.SALES_ORDER_OLD).Opportunity__c;
                                break;
                            }
                        }
                        if (String.isNotBlank(rb.OPP_RECORDID)) {
                            for (OrderUpdateWrapper.ORDER_ITEMS item : rb.ORDER_ITEMS) {
                                if (String.isBlank(item.OPP_RECORDID)) {
                                    item.OPP_RECORDID = rb.OPP_RECORDID;
                                }
                            }
                        }
                    }
                }
            }

            Boolean hasOrderIdAndOliId = true;

            for (OrderUpdateWrapper.Order requestBody : requestBodyLst) {
                if (String.isBlank(requestBody.ORDER_ID) || String.isBlank(requestBody.OPP_RECORDID)) {
                    hasOrderIdAndOliId = false;
                }

                if (hasOrderIdAndOliId) {
                    salesOrderInsert(requestBody, custCodetoAccId);
                }

                if(String.isNotBlank(requestBody.CONTRACT)){
                    conSOSet.add(requestBody.CONTRACT);
                }
                if (String.isNotBlank(requestBody.OPP_RECORDID)) {
                    if (String.isNotBlank(requestBody.SALES_ORDER)) {
                        soRefToOppIdMap.put(requestBody.SALES_ORDER.toString(), requestBody.OPP_RECORDID.toString());
                    }
                    if (String.isNotBlank(requestBody.PO_NUMBER)) {
                        poRefToOppIdMap.put(requestBody.PO_NUMBER.toString(), requestBody.OPP_RECORDID.toString());
                    }
                }
                if (String.isNotBlank(requestBody.PO_NUMBER)) {
                    poNumberDecSet.add(requestBody.PO_NUMBER);
                }

                //loop on all orderLine items
                if (requestBody.ORDER_ITEMS != null && requestBody.ORDER_ITEMS.size() > 0) {
                    for (OrderUpdateWrapper.ORDER_ITEMS item : requestBody.ORDER_ITEMS) {
                        if (item.CUSTOMER_CODE != null) {
                            customerCodeSet.add(item.CUSTOMER_CODE);
                        }
                    }
                }
            }

            oppIdSet.addAll(soRefToOppIdMap.values());
            oppIdSet.addAll(poRefToOppIdMap.values());

            for (Account acc : [SELECT Id, AccountNumber FROM Account WHERE AccountNumber IN :customerCodeSet]) {
                custCodetoAccId.put(acc.AccountNumber, acc.Id);
            }

            Map<Id, Opportunity> oppMap = new Map<Id, Opportunity>([SELECT Id, Name, (SELECT Id, SO_Reference_Id__c, isPrimary__c FROM Orders__r) FROM Opportunity WHERE Id IN :oppIdSet]);
            for (String oppId : oppMap.KeySet()) {
                for (Order__c ord : oppMap.get(oppId).Orders__r) {
                    if (ord.isPrimary__c) {
                        oppIdToOrdSoMap.put(oppId, ord);
                    }
                }
            }
            for (Order__c ord : [SELECT Id, Status__c, Order_Reason__c, Sales_Org__c,
                                 Repeat_Order__c, Opportunity__c, Cust_ref_PODate__c,
                                 Cust_ref_PO__c, SO_Reference_Id__c
                                 FROM Order__c
                                 WHERE Cust_ref_PO__c IN :poNumberDecSet
                                 OR SO_Reference_Id__c IN :soRefToOppIdMap.KeySet()
                                 OR SO_Reference_Id__c IN:conSOSet ]) {
                existSoRefToOrdMap.put(ord.SO_Reference_Id__c, ord);
                if (ord.Cust_ref_PO__c != null) {
                    existPoRefToOrdMap.put(ord.Cust_ref_PO__c, ord);
                }
            }


            List<SalesOrder__c> soInsert = new List<SalesOrder__c>();
            for (OrderUpdateWrapper.Order requestBody : requestBodyLst) {
                 System.debug('here');
                if (String.isBlank(requestBody.OPP_RECORDID) || String.isBlank(requestBody.SALES_ORDER)) {
                    continue;
                }
                String poNumDec = String.isNotBlank(requestBody.PO_NUMBER) ? requestBody.PO_NUMBER : null;
                if (oppMap.containsKey(requestBody.OPP_RECORDID) && !existSoRefToOrdMap.containsKey(requestBody.SALES_ORDER) && poNumDec != null && existPoRefToOrdMap.containsKey(poNumDec)) {
                    //if SO not exists
                    if (String.isBlank(requestBody.CONTRACT) &&
                        oppIdToOrdSoMap.containsKey(requestBody.OPP_RECORDID) &&
                        String.isNotBlank(oppIdToOrdSoMap.get(requestBody.OPP_RECORDID).SO_Reference_Id__c)) {

                        //create repeat
                        Map<String, Object> OrderDetailMap = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(requestBody));
                        Order__c o = processRequestBody(OrderDetailMap);
                        o.Id = null;
                        o.Repeat_Order__c = true;
                        o.sales_Org__c = '1100';
                        oredrToUpsert.add(o);

                        oliToSoMap.put(requestBody.SALES_ORDER,processOrderLineItem(requestBody));
                    } else {
                        //update Order
                        Map<String, Object> OrderDetailMap = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(requestBody));
                        Order__c o = processRequestBody(OrderDetailMap);
                        o.Contract_Order__c = String.isNotBlank(requestBody.CONTRACT) && existSoRefToOrdMap.containsKey(requestBody.CONTRACT)?existSoRefToOrdMap.get(requestBody.CONTRACT).Id:null;
                        oredrToUpsert.add(o);
                    }
                    soInsert.addAll(salesOrderInsert(requestBody, custCodetoAccId));
                } else if (existSoRefToOrdMap.containsKey(requestBody.SALES_ORDER) && existSoRefToOrdMap.get(requestBody.SALES_ORDER).Opportunity__c != soRefToOppIdMap.get(requestBody.SALES_ORDER)) {
                    //update opportunity Id
                    Order__c ord = new Order__c();
                    ord.Id = requestBody.ORDER_ID;
                    ord.Opportunity__c = requestBody.OPP_RECORDID;
                    oredrToUpsert.add(ord);
                }
            }

            List<Order_Line_Item__c> oliLstToInsert = new List<Order_Line_Item__c>();
            Database.UpsertResult[] srList = Database.Upsert(oredrToUpsert, false);
            for (integer i=0; i<srList.size();i++) {
                if (srList[i].isSuccess()) {
                    OrderWrapper.OrderResponseWrapper ordRes = new OrderWrapper.OrderResponseWrapper('success', 'Record updated', srList[i].getId());
                    orderResponse.add(ordRes);
                    if(srList[i].isCreated() && String.isNotBlank(oredrToUpsert[i].SO_Reference_Id__c)
                       && oliToSoMap.containsKey(oredrToUpsert[i].SO_Reference_Id__c)){
                           for(Order_Line_Item__c oli:oliToSoMap.get(oredrToUpsert[i].SO_Reference_Id__c)){
                               oli.Order__c = srList[i].getId();
                               oliLstToInsert.add(oli);
                           }

                	}
                }else {
                    for (Database.Error err : srList[i].getErrors()) {
                        OrderWrapper.OrderResponseWrapper ordRes = new OrderWrapper.OrderResponseWrapper('error', err.getMessage(), null);
                        orderResponse.add(ordRes);
                    }
                }
            }

            Database.SaveResult[] srList1 = Database.insert(oliLstToInsert, false);
            for (Integer i = 0; i < srList1.size(); i++) {
                if (!srList1[i].isSuccess()) {
                    for (Database.Error err : srList1[i].getErrors()) {
                        orderResponse.add(new OrderWrapper.OrderResponseWrapper('error', 'OLI insert failed: ' + err.getMessage(), null));
                    }
                }
            }

            System.debug(soInsert);
            Database.SaveResult[] saveList = Database.insert(soInsert, false);
            for (Integer i = 0; i < saveList.size(); i++) {
                if (!saveList[i].isSuccess()) {
                    for (Database.Error err : saveList[i].getErrors()) {
                        orderResponse.add(new OrderWrapper.OrderResponseWrapper('error', 'SalesOrder insert failed: ' + err.getMessage(), null));
                    }
                }
            }

            res.statusCode = 200;
            res.responseBody = Blob.valueOf(JSON.serialize(orderResponse));
        } catch (DmlException dmlEx) {
            RestContext.response.statusCode = 400;
            RestContext.response.responseBody = Blob.valueOf('Error: ' + dmlEx.getMessage());
        } catch (Exception e) {
            RestContext.response.statusCode = 500;
            RestContext.response.responseBody = Blob.valueOf('Error: ' + e.getMessage());
        }

        // Delivery / PGI lines -> Dispatch__c (runs after the SalesOrder insert above so it can link to it)
        try {
            for (Database.UpsertResult r : DispatchSync.upsertFromOrders(req.requestBody.toString())) {
                orderResponse.add(new OrderWrapper.OrderResponseWrapper(r.isSuccess() ? 'success' : 'error',
                    r.isSuccess() ? 'Dispatch upserted' : 'Error while upserting the dispatch: ' + r.getErrors()[0].getMessage(), r.getId()));
            }
            if (res.statusCode == 200) {
                res.responseBody = Blob.valueOf(JSON.serialize(orderResponse));
            }
        } catch (Exception e) {
            ExceptionLogger.logException(e);
        }
    }

    private static Order__c processRequestBody(Map<String, Object> OrderDetailMap) {
        Order__c o = new Order__c();
        for (String key : OrderDetailMap.KeySet()) {
            if (fieldMap.containsKey(key)) {
                System.debug(key);
                switch on fieldMap.get(key).Data_Type__c {
                    when 'Date' {
                        String dateVal = OrderDetailMap.get(key) != null ? String.valueOf(OrderDetailMap.get(key)).trim() : '';
                        // A blank date from SAP keeps the Order's value (same as OrderLifeCycleIntegration)
                        if (String.isNotBlank(dateVal)) {
                            o.put(fieldMap.get(key).Salesforce_API_Name__c, Date.valueOf(dateVal));
                        }
                    }
                    when 'Decimal' {
                        String decVal = OrderDetailMap.get(key) != null ? String.valueOf(OrderDetailMap.get(key)).trim() : '';
                        o.put(fieldMap.get(key).Salesforce_API_Name__c, String.isNotBlank(decVal) ? Decimal.valueOf(decVal) : null);
                    }
                    when else {
                        o.put(fieldMap.get(key).Salesforce_API_Name__c, OrderDetailMap.get(key));
                    }
                }
            }
        }
        return o;
    }

    private static List<Order_Line_Item__c> processOrderLineItem(OrderUpdateWrapper.Order requestBody){
        List<Order_Line_Item__c> oliLst = new List<Order_Line_Item__c>();
        for (OrderUpdateWrapper.ORDER_ITEMS orderItem : (List<OrderUpdateWrapper.ORDER_ITEMS>) JSON.deserialize(JSON.serialize(requestBody.ORDER_ITEMS), List<OrderUpdateWrapper.ORDER_ITEMS>.class)) {
            Order_Line_Item__c oli = new Order_Line_Item__c();
            Map<String,Object> oliWrap = (Map<String,Object>) JSON.deserializeUntyped(JSON.serialize(orderItem));
            for (String key : oliWrap.KeySet()) {
                if (oliFieldMap.containsKey(key)) {
                    System.debug(key);
                    switch on oliFieldMap.get(key).Data_Type__c {
                        when 'Date' {
                            String dateVal = oliWrap.get(key) != null ? String.valueOf(oliWrap.get(key)).trim() : '';
                            oli.put(oliFieldMap.get(key).Salesforce_API_Name__c, String.isNotBlank(dateVal) ? Date.valueOf(dateVal) : null);
                        }
                        when 'Decimal' {
                            String decVal = oliWrap.get(key) != null ? String.valueOf(oliWrap.get(key)).trim() : '';
                            oli.put(oliFieldMap.get(key).Salesforce_API_Name__c, String.isNotBlank(decVal) ? Decimal.valueOf(decVal) : null);
                        }
                        when else {
                            oli.put(oliFieldMap.get(key).Salesforce_API_Name__c, oliWrap.get(key));
                        }
                    }
                }
            }
            oli.id = null;
            oliLst.add(oli);
        }
        return oliLst;
    }

    private static List<SalesOrder__c> salesOrderInsert(OrderUpdateWrapper.Order reqbody, Map<String, ID> custCodetoAccId) {
        List<SalesOrder__c> SoList = new List<SalesOrder__c>();
        for (OrderUpdateWrapper.ORDER_ITEMS orderItem : (List<OrderUpdateWrapper.ORDER_ITEMS>) JSON.deserialize(JSON.serialize(reqbody.ORDER_ITEMS), List<OrderUpdateWrapper.ORDER_ITEMS>.class)) {
            SalesOrder__c salesOrder = new SalesOrder__c();
            salesOrder.CUSTOMER_CODE__c = custCodetoAccId.get(orderItem.CUSTOMER_CODE);
            salesOrder.OPP_CODE__c = orderItem.OPP_CODE;
            salesOrder.MATERIAL_DES__c = orderItem.MATERIAL_DES;
            salesOrder.ITEM_QTY__c = orderItem.ITEM_QTY;
            salesOrder.ITEM_QTY_BAL__c = orderItem.ITEM_QTY_BAL;
            salesOrder.UOM__c = orderItem.UOM;
            salesOrder.Item_Status__c = orderItem.ITEM_STATUS;
            salesOrder.ORDER_ID__c = !String.isBlank(orderItem.ORDER_ID) ? orderItem.ORDER_ID : null;
            salesOrder.Opportunity__c = orderItem.OPP_RECORDID;
            salesOrder.Sales_Document__c = reqbody.SALES_ORDER;
            salesOrder.PO_DATE__c = String.isNotBlank(reqbody.PO_DATE) ? Date.valueOf(reqbody.PO_DATE) : null;
            salesOrder.ORDER_STATUS__c = reqbody.ORDER_STATUS;
            salesOrder.Order_Type__c = reqbody.ORDER_TYPE;
            salesOrder.SALES_ORDER__c = reqbody.SALES_ORDER;
            salesOrder.SALES_ORDER_OLD__c = orderItem.SALES_ORDER_OLD;

            SoList.add(salesOrder);
        }

        return SoList;
    }
}