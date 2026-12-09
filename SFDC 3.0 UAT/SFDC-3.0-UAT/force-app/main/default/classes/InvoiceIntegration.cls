/*
for Invoice creation from SAP to SFDC : InvoiceIntegration.createInvoice
*/
@RestResource(urlMapping='/invoice/*')
global class InvoiceIntegration {
    
    @HttpPost
    global static void createInvoice() {
        try {
            // Parse the request body
            RestRequest req = RestContext.request;
            RestResponse res = RestContext.response;
            List<InvoiceWrapperClass.InvoiceResponseWrapper> responseList = new List<InvoiceWrapperClass.InvoiceResponseWrapper>();
            System.debug(req.requestBody.toString());
            
            // Deserialize the request body
            List<InvoiceWrapperClass.InvoiceWrapper> requestBodyList = (List<InvoiceWrapperClass.InvoiceWrapper>) JSON.deserialize(req.requestBody.toString(), List<InvoiceWrapperClass.InvoiceWrapper>.class);
            System.debug(requestBodyList);
            
            // Validate the input
            if (requestBodyList == null || requestBodyList.isEmpty()) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: Request body cannot be empty.');
                return;
            }
            
            //get field Mapping
            Map<String,FieldsMapping__c> invFieldMap = new Map<String,FieldsMapping__c>();
            Map<String,FieldsMapping__c> ordFieldMap = new Map<String,FieldsMapping__c>();
            Map<String,FieldsMapping__c> orderLineFieldMap = new Map<String,FieldsMapping__c>();
            for (FieldsMapping__c invFieldsMapping : [select Id,Data_Type__c, Salesforce_API_Name__c, SAP_Api_Name__c, Salesforce_Object__c from FieldsMapping__c where Salesforce_Object__c IN ('Order','OrderLineItem','Invoice')]){
                switch on invFieldsMapping.Salesforce_Object__c{
                    when 'Order'{
                        ordFieldMap.put(invFieldsMapping.SAP_Api_Name__c,invFieldsMapping);
                    }
                    when 'OrderLineItem'{
                        orderLineFieldMap.put(invFieldsMapping.SAP_Api_Name__c,invFieldsMapping);
                    }
                    when 'Invoice'{
                        invFieldMap.put(invFieldsMapping.SAP_Api_Name__c,invFieldsMapping);
                    }
                }
                
            } 
            
            //strt changes
            Map<String,Object> ordItemMap = new Map<String,Object>();
            Map<Id,order__c> ordLst =  new Map<Id,Order__c>();
            for(InvoiceWrapperClass.InvoiceWrapper requestBody : requestBodyList){
                Map<String, Object> wrapperMap = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(requestBody));
                if(wrapperMap.get('ORDER_ITEMS')==null || String.isBlank(wrapperMap.get('ORDER_ID').toString())){
                    InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'Field ORDER_ITEMS cannot be blank.', null, (String) wrapperMap.get('SALES_ORDER'));
                    responseList.add(invRes);
                    continue;
                }
                ordItemMap.put(wrapperMap.get('ORDER_ID').toString(),wrapperMap.get('ORDER_ITEMS'));
                Order__c ord = new Order__c();
                for(String key:wrapperMap.keySet()){                    
                    if(ordFieldMap.containskey(key)){
                        Switch on ordFieldMap.get(key).Data_Type__c{
                            when 'Date'{
                                if(wrapperMap.get(key) != null && wrapperMap.get(key) != 'null'){
                                    ord.put(ordFieldMap.get(key).Salesforce_API_Name__c,date.valueOf(wrapperMap.get(key).toString()));
                                }
                            }
                            when else {
                                ord.put(ordFieldMap.get(key).Salesforce_API_Name__c,wrapperMap.get(key));
                            }
                        } 
                        
                    }
                }
                ordLst.put(ord.Id,ord);
            }
            
            
            Map<String,Object> delMap = new Map<String,Object>();
            Map<Id,Order_Line_Item__c> oliMap = new Map<Id,Order_Line_Item__c>();
            Map<Id,Order__c> ordMap = new Map<Id,Order__c>();
            for(String ordId : ordItemMap.KeySet()){
                for(InvoiceWrapperClass.ORDER_ITEMS  ordItm : (List<InvoiceWrapperClass.ORDER_ITEMS>) JSON.deserialize(JSON.serialize(ordItemMap.get(ordId)),List<InvoiceWrapperClass.ORDER_ITEMS>.class)){          
                    Map<String, Object> wrapperMap = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(ordItm));
                    if(wrapperMap.get('DEL_ITEMS')==null && String.isBlank(wrapperMap.get('ORDER_ITEM').toString())){
                        InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'Field DEL_ITEMS cannot be blank.', null, (String) wrapperMap.get('ORDER_ITEM'));
                        responseList.add(invRes);
                        continue;
                    }
                    delMap.put(wrapperMap.get('OLI_ID').toString(),wrapperMap.get('DEL_ITEMS'));
                    Order_Line_Item__c ordLineItm = new Order_Line_Item__c();
                    for(String key:wrapperMap.keySet()){                        
                        if(orderLineFieldMap.containsKey(key)){
                            Switch on orderLineFieldMap.get(key).Data_Type__c{
                                when 'Date'{
                                    ordLineItm.put(orderLineFieldMap.get(key).Salesforce_API_Name__c,date.valueOf(wrapperMap.get(key).toString()));
                                }
                                when else {
                                    ordLineItm.put(orderLineFieldMap.get(key).Salesforce_API_Name__c,wrapperMap.get(key));
                                }
                            }
                        }
                         system.debug('+++key+++'+key); 
                    } 
                
                    oliMap.put(ordLineItm.Id,ordLineItm);
                    ordMap.put(ordLineItm.Id,ordLst.get(ordId));
                }
                
            }
            
            List<Invoice__c> invToInsert = new List<Invoice__C>();
            for(String ordItmId : delMap.KeySet()){
                for(InvoiceWrapperClass.DEL_ITEMS  delItm : (List<InvoiceWrapperClass.DEL_ITEMS>) JSON.deserialize(JSON.serialize(delMap.get(ordItmId)),List<InvoiceWrapperClass.DEL_ITEMS>.class)){
                    Map<String, Object> wrapperMap = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(delItm));
                    Invoice__c inv = new Invoice__c();
                    for(String key:wrapperMap.keySet()){                        
                        if(invFieldMap.containskey(key)){
                            Switch on invFieldMap.get(key).Data_Type__c{
                                when 'Date'{ //need to check null value for date here 
                                    if(wrapperMap.get(key) != Null && wrapperMap.get(key) !='null'){
                                        inv.put(invFieldMap.get(key).Salesforce_API_Name__c, date.valueOf(wrapperMap.get(key).toString()));
                                    }
                                }
                                when else {
                                    inv.put(invFieldMap.get(key).Salesforce_API_Name__c, wrapperMap.get(key));
                                }
                            }
                        } 
                        
                    }
                     system.debug('+++ordItmId++++'+ordItmId);
                    inv.Order_Line_Item__c = ordItmId;  // Ashish : looks unnecessary 
                    System.debug('invToInsert:before::'+invToInsert);
           
                    invToInsert.add(inv);
                }
            }
            
            System.debug('invToInsert:::'+invToInsert);
            System.debug('ordMap:::'+ordMap);
            System.debug('oliMap:::'+oliMap);
            
            //start DMLs
            Set<Order_Line_Item__c> oliToUpdate = new Set<Order_Line_Item__c>();
            Set<Order__c> ordToUpdate = new Set<Order__c>();
            Database.SaveResult[] srList = Database.insert(invToInsert, false);
            for (Integer i=0; i<srList.size(); i++) {
                if (srList[i].isSuccess()) {
                    oliToUpdate.add(oliMap.get(invToInsert[i].Order_Line_Item__c));
                }
                else {        
                    for(Database.Error err : srList[i].getErrors()) {
                        InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', err.getMessage(), null);
                        responseList.add(invRes);
                    }
                }
            }
            
            List<Order_Line_Item__c> oliUpdateLst =new List<Order_Line_Item__c>(oliToUpdate);
            Database.SaveResult[] srListOli = Database.Update(oliUpdateLst, false);
            for (Integer i=0; i<srListOli.size(); i++) {
                if (srListOli[i].isSuccess()) {
                    ordToUpdate.add(ordMap.get(oliUpdateLst[i].Id));
                }
                else {        
                    for(Database.Error err : srListOli[i].getErrors()) {
                        InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', err.getMessage(), null);
                        responseList.add(invRes);
                    }
                }
            }
            
            Database.SaveResult[] srListOrd = Database.Update(new List<Order__c>(ordToUpdate), false);
            for (Database.SaveResult sr:srListOrd) {
                if (sr.isSuccess()) {
                    InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('success', 'Record Created',null);
                    responseList.add(invRes);
                }
                else {        
                    for(Database.Error err : sr.getErrors()) {
                        InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', err.getMessage(), null);
                        responseList.add(invRes);
                    }
                }
            }
            
            try {
                SalesOrderHandler.createSalesOrder(requestBodyList);
            } catch (Exception soEx) {
                responseList.add(new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'SalesOrder creation failed: ' + soEx.getMessage(), null));
            }

            // Set the response
            res.statusCode = 201; // HTTP 201 Created
            res.responseBody = Blob.valueOf(JSON.serialize(responseList));
            
        }catch (DmlException dmlEx) {
            RestContext.response.statusCode = 400;
            RestContext.response.responseBody = Blob.valueOf('Error: ' + dmlEx.getMessage());
        } catch (Exception e) {
            RestContext.response.statusCode = 500;
            RestContext.response.responseBody = Blob.valueOf('Error: ' + e.getMessage());
        }
    }
}