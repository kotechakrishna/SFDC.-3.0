@RestResource(urlMapping='/NPD/*')
global class NPDInt {
    
    private static Map<String, FieldsMapping__c> fieldMap = new Map<String, FieldsMapping__c>();
    
    @HttpPatch
    global static void updateOpportunity() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;
        List<NpdWrapper> requestBodyLst = new List<NpdWrapper>();
        
        try {
            requestBodyLst = (List<NpdWrapper>) JSON.deserialize(req.requestBody.toString(), List<NpdWrapper>.class);
        } catch (Exception e) {
            System.debug('Error updating orders: ' + e.getMessage());
            res.statusCode = 400;
            res.responseBody = Blob.valueOf('Error updating orders: ' + e.getMessage());
            return;
        }
        
        List<NpdWrapper.NpdResponseWrapper> responseWrappers = new List<NpdWrapper.NpdResponseWrapper>();
        
        // Load field mapping
        for (FieldsMapping__c ordFieldsMapping : [SELECT Id, Data_Type__c, Salesforce_API_Name__c, SAP_Api_Name__c, Salesforce_Object__c FROM FieldsMapping__c WHERE Salesforce_Object__c = 'Opportunity']) {
            fieldMap.put(ordFieldsMapping.SAP_Api_Name__c, ordFieldsMapping);
        }
        Set<Id> oppIds = new Set<Id>();
        
        for (NpdWrapper requestBody : requestBodyLst){
            oppIds.add(requestBody.Opportunity_Id);
        }
        Map<id,Opportunity> oppIdmap = new Map <Id,Opportunity>();
        for(Opportunity opp: [SELECT Id, StageName, SAP_RFQ_Number__c FROM Opportunity WHERE Id in :oppIds]){
            oppIdmap.put(opp.Id,opp);
        }
        // Update Opportunities
        List<Opportunity> opportunitiesToUpdate = new List<Opportunity>();
        for (NpdWrapper requestBody : requestBodyLst) {
            NpdWrapper.NpdResponseWrapper responseWrapper = new NpdWrapper.NpdResponseWrapper('', '', requestBody.Opportunity_Id);
            try {
                Opportunity opp = oppIdmap.get(requestBody.Opportunity_Id);
                
                // Update fields using field mapping
                for (String key : requestBody.getMap().keySet()) {
                    if (fieldMap.containsKey(key)) {
                        FieldsMapping__c fieldMapping = fieldMap.get(key);
                        opp.put(fieldMapping.Salesforce_API_Name__c, requestBody.getMap().get(key));
                    }
                }
                
                opportunitiesToUpdate.add(opp);
                
                responseWrapper.Status = 'success';
                responseWrapper.Message = 'Record updated successfully';
            } catch (Exception e) {
                responseWrapper.Status = 'error';
                responseWrapper.Message = 'Error updating record: ' + e.getMessage();
            }
            responseWrappers.add(responseWrapper);
        }
        
        if (!opportunitiesToUpdate.isEmpty()) {
            Database.SaveResult[] srList = Database.update(opportunitiesToUpdate, false);
            for (Integer i = 0; i < srList.size(); i++) {
                if (!srList[i].isSuccess()) {
                    for (Database.Error err : srList[i].getErrors()) {
                        responseWrappers[i].Status = 'error';
                        responseWrappers[i].Message = 'Error updating record: ' + err.getMessage();
                    }
                }
            }
        }
        
        res.statusCode = 200;
        res.responseBody = Blob.valueOf(JSON.serialize(responseWrappers));
    }
    
    @HttpPost
    global static void createOrder() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;
        List<OrderWrapper.OrderResponseWrapper> responseList = new List<OrderWrapper.OrderResponseWrapper>();
        
        try {
            List<Object> requestBodyList = (List<Object>) JSON.deserializeUntyped(req.requestBody.toString());
            if (requestBodyList == null || requestBodyList.isEmpty()) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: Request body cannot be empty.');
                return;
            }
            Map<String, FieldsMapping__c> orderFieldMap = new Map<String, FieldsMapping__c>();
            Map<String, FieldsMapping__c> orderLineItemFieldMap = new Map<String, FieldsMapping__c>();
            for (FieldsMapping__c orderFieldsMapping : [SELECT Id, Data_Type__c, Salesforce_API_Name__c, SAP_Api_Name__c, Salesforce_Object__c FROM FieldsMapping__c WHERE Salesforce_Object__c = 'Order']) {
                orderFieldMap.put(orderFieldsMapping.SAP_Api_Name__c, orderFieldsMapping);
            }
            for (FieldsMapping__c orderLineItemFieldsMapping : [SELECT Id, Data_Type__c, Salesforce_API_Name__c, SAP_Api_Name__c, Salesforce_Object__c FROM FieldsMapping__c WHERE Salesforce_Object__c = 'OrderLineItem']) {
                orderLineItemFieldMap.put(orderLineItemFieldsMapping.SAP_Api_Name__c, orderLineItemFieldsMapping);
            }
            List<Order__c> ordersToCreate = new List<Order__c>();
            Map<String, Id> orderIdMap = new Map<String, Id>();
            Map<String, Id> accountIdMap = new Map<String, Id>();
            Map<String, Id> product2IdMap = new Map<String, Id>();
            for (Object obj : requestBodyList) {
                Map<String, Object> requestBody = (Map<String, Object>) obj;
                Order__c order = new Order__c();
                // Update order fields using field mapping
                for (String key : orderFieldMap.keySet()) {
                    FieldsMapping__c fieldMapping = orderFieldMap.get(key);
                    if (requestBody.containsKey(fieldMapping.SAP_Api_Name__c)) {
                        updateOrderField(order, fieldMapping, requestBody);
                    }
                }
                String soldToAccountNumber = (String) requestBody.get('Sold_to');
                String shipToAccountNumber = (String) requestBody.get('Ship_to');
                if (!accountIdMap.containsKey(soldToAccountNumber)) {
                    Account soldToAccount = [SELECT Id FROM Account WHERE AccountNumber = :soldToAccountNumber LIMIT 1];
                    accountIdMap.put(soldToAccountNumber, soldToAccount.Id);
                }
                if (!accountIdMap.containsKey(shipToAccountNumber)) {
                    Account shipToAccount = [SELECT Id FROM Account WHERE AccountNumber = :shipToAccountNumber LIMIT 1];
                    accountIdMap.put(shipToAccountNumber, shipToAccount.Id);
                }
                order.Sold_to_Party__c = accountIdMap.get(soldToAccountNumber);
                order.Ship_to_Party__c = accountIdMap.get(shipToAccountNumber);
                ordersToCreate.add(order);
            }
            if (!ordersToCreate.isEmpty()) {
                insert ordersToCreate;
            }
            for (Order__c order : ordersToCreate) {
                orderIdMap.put(order.Opportunity__c, order.Id);
            }
            List<Order_Line_Item__c> orderLineItemsToCreate = new List<Order_Line_Item__c>();
            for (Object obj : requestBodyList) {
                Map<String, Object> requestBody = (Map<String, Object>) obj;
                List<Object> orderItemsList = (List<Object>) requestBody.get('ORDER_ITEMS');
                for (Object orderItemObj : orderItemsList) {
                    Map<String, Object> orderItem = (Map<String, Object>) orderItemObj;
                    Order_Line_Item__c orderLineItem = new Order_Line_Item__c();
                    orderLineItem.Order__c = orderIdMap.get((String) requestBody.get('Opp_Id'));
                    
                    String materialSku = (String) orderItem.get('MATERIAL_SKU');
                    if (!product2IdMap.containsKey(materialSku)) {
                        Product2 product = [SELECT Id FROM Product2 WHERE StockKeepingUnit = :materialSku LIMIT 1];
                        product2IdMap.put(materialSku, product.Id);
                    }
                    orderLineItem.Material__c = product2IdMap.get(materialSku);
                    // Update order line item fields using field mapping
                    for (String key : orderLineItemFieldMap.keySet()) {
                        FieldsMapping__c fieldMapping = orderLineItemFieldMap.get(key);
                        if (orderItem.containsKey(fieldMapping.SAP_Api_Name__c)) {
                            updateOrderLineItemField(orderLineItem, fieldMapping, orderItem);
                        }
                    }
                    orderLineItemsToCreate.add(orderLineItem);
                }
            }
            if (!orderLineItemsToCreate.isEmpty()) {
                insert orderLineItemsToCreate;
            }
            for (Order__c order : ordersToCreate) {
                OrderWrapper.OrderResponseWrapper responseWrapper = new OrderWrapper.OrderResponseWrapper('success', 'Order and Order Line Items created successfully', order.Id);
                responseList.add(responseWrapper);
            }
            res.statusCode = 201; // HTTP 201 Created
            res.responseBody = Blob.valueOf(JSON.serialize(responseList));
        } catch (Exception e) {
            RestContext.response.statusCode = 500;
            RestContext.response.responseBody = Blob.valueOf('Error: ' + e.getMessage());
        }
    }
    
    private static void updateOrderField(Order__c order, FieldsMapping__c fieldMapping, Map<String, Object> requestBody) {
        switch on fieldMapping.Data_Type__c {
            when 'Date' {
                order.put(fieldMapping.Salesforce_API_Name__c, date.valueOf(String.valueOf(requestBody.get(fieldMapping.SAP_Api_Name__c))));
            }
            when 'Integer' {
                order.put(fieldMapping.Salesforce_API_Name__c, Integer.valueOf(String.valueOf(requestBody.get(fieldMapping.SAP_Api_Name__c))));
            }
            when 'Decimal' {
                order.put(fieldMapping.Salesforce_API_Name__c, Decimal.valueOf(String.valueOf(requestBody.get(fieldMapping.SAP_Api_Name__c))));
            }
            when else {
                order.put(fieldMapping.Salesforce_API_Name__c, requestBody.get(fieldMapping.SAP_Api_Name__c));
            }
        }
    }
    
    private static void updateOrderLineItemField(Order_Line_Item__c orderLineItem, FieldsMapping__c fieldMapping, Map<String, Object> orderItem) {
        switch on fieldMapping.Data_Type__c {
            when 'Date' {
                orderLineItem.put(fieldMapping.Salesforce_API_Name__c, date.valueOf(String.valueOf(orderItem.get(fieldMapping.SAP_Api_Name__c))));
            }
            when 'Decimal' {
                orderLineItem.put(fieldMapping.Salesforce_API_Name__c, Decimal.valueOf(String.valueOf(orderItem.get(fieldMapping.SAP_Api_Name__c))));
            }
            when 'Integer' {
                orderLineItem.put(fieldMapping.Salesforce_API_Name__c, Integer.valueOf(String.valueOf(orderItem.get(fieldMapping.SAP_Api_Name__c))));
            }
            when else {
                orderLineItem.put(fieldMapping.Salesforce_API_Name__c, orderItem.get(fieldMapping.SAP_Api_Name__c));
            }
        }
    }
}