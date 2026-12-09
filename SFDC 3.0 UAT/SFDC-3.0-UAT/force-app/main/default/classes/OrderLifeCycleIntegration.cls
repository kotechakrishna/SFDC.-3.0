/*
processes different orders and creates Invoices
*/

@RestResource(urlMapping='/OrderLifeCycle/*')
global class OrderLifeCycleIntegration {

    private static IntgMsg__c intMsg = new IntgMsg__c();
    private static Set<String> custCodeSet = new Set<String>();
    private static Set<String> ordIdSet = new Set<String>();
    private static Map<String,String> soToContMap = new Map<String,String>();
    private static Map<String,Account> custToAccIdMap = new Map<String,Account>();
    private static Map<String,String> soToCustCodeMap = new Map<String,String>();
    private static Map<String,String> ordIdToOwnerMap = new Map<String, String>();
    private static Set<String> contSoSet = new Set<String>();
    private static Set<String> prodSkuSet = new Set<String>();
    private static List<Order__c> ordToUpdate = new List<Order__c>();
    private static List<SalesOrder__c> soToUpsert = new List<SalesOrder__c>();
    private static List<Dispatch__c> dispatchToInsert = new List<Dispatch__c>();
    private static List<Order_Line_Item__c> oliToUpdate = new List<Order_Line_Item__c>();
    private static Map<String,Product2> prodSkuToIdMap = new Map<String,Product2>();
    private static Map<String,FieldsMapping__c> ordFieldMap = new Map<String,FieldsMapping__c>();
    private static Map<String,FieldsMapping__c> dispatchFieldMap = new Map<String,FieldsMapping__c>();
    private static Map<String,FieldsMapping__c> orderLineFieldMap = new Map<String,FieldsMapping__c>();
    private static Map<String,List<Dispatch__c>> dispatchToInsertMap = new Map<String,List<Dispatch__c>>();
    private static List<InvoiceWrapperClass.InvoiceResponseWrapper> responseList = new List<InvoiceWrapperClass.InvoiceResponseWrapper>();
    private static Map<String,Schema.RecordTypeInfo> rtMapByDeveloperName = Schema.SObjectType.Order__c.getRecordTypeInfosByDeveloperName();

    private static final List<String> REQ_FIELDS_NONEXIST = new List<String>{'SALES_ORDER','CUSTOMER_CODE','MATERIAL_DES'};
    private static final List<String> REQ_FIELDS_EXIST = new List<String>{'ORDER_ITEMS','ORDER_ID','OPP_RECORDID','SALES_ORDER','CUSTOMER_CODE','MATERIAL_DES'};
	private static final Map<String, String> dependentToControllingMap = new Map<String, String>{
                'ZDOM' => 'Standard_Order',
                    'ZEXO' => 'Standard_Order',
                    'ZQC' => 'Contract_Order',
                    'ZQT' => 'Contract_Order',
                    'ZDLZ' => 'Scheduling_Agreement',
                    'ZSCH' => 'Scheduling_Agreement'
                    };

	@HttpPost
	global static void processOrder() {
        try{

            RestRequest req = RestContext.request;
            RestResponse res = RestContext.response;


            // Deserialize the request body
            List<InvoiceWrapperClass.InvoiceWrapper> requestBodyList = (List<InvoiceWrapperClass.InvoiceWrapper>) JSON.deserialize(req.requestBody.toString(), List<InvoiceWrapperClass.InvoiceWrapper>.class);

            // Validate the input
            if (requestBodyList == null || requestBodyList.isEmpty()) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: Request body cannot be empty.');

               	intMsg =  IntegrationLogger.logIntegration(null,null,res.responseBody.toString(),'Sync',true,false,'OrderLifeCycleIntegration',false,'Order',null,'Blank',null);
                return;
            }

            //get field Mapping
            getFieldMap();

            intMsg =  IntegrationLogger.logIntegration(null,req.requestBody.toString(),null,'Sync',true,false,'OrderLifeCycleIntegration',false,'Order',null,'In Progress',null);
            intMsg.APIStatus__c = 'Success';
            intMsg.status__c = 'Processed';

            for(InvoiceWrapperClass.InvoiceWrapper requestBody: requestBodyList){
                if(String.isBlank(requestBody.SALES_ORDER)){
                    res.statusCode = 400;
                    res.responseBody = Blob.valueOf('Error: SALES_ORDER cannot be empty.');

                    intMsg.Resp__c = res.responseBody.toString();
                    intMsg.status__c = 'Exception';
                    intMsg.APIStatus__c = 'Failure';
                    continue;
                } else {
                    if(requestBody.ORDER_ITEMS.isEmpty()){
                        InvoiceWrapperClass.InvoiceResponseWrapper invres = new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'Error: ORDER_ITEMS cannot be empty.', null);
                        responseList.add(invres);

                        intMsg.status__c = 'Exception';
                        intMsg.APIStatus__c = 'Failure';
                        continue;
                    }

                    Map<String, Object> headerMap = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(requestBody));
                     if(headerMap.get('CONTRACT') != null && String.isNotBlank(headerMap.get('CONTRACT').toString())){
                            contSoSet.add(headerMap.get('CONTRACT').toString());
                        }

                    if(headerMap.get('ORDER_ID') != null && String.isNotBlank(headerMap.get('ORDER_ID').toString())){
                        Order__c ord;

                        System.debug('ORDER_ITEMS-->'+requestBody.ORDER_ITEMS);
                        List<Order_Line_Item__c> oliLst = changeExistingOrderLineItem(requestBody,requestBody.ORDER_ITEMS);
                        if(oliLst == null){
                            continue;
                        }
                            ord = changeExistingOrder(headerMap);
                            if(ord == null){
                                continue;
                            }

                            oliToUpdate.addAll(oliLst);
                            ordToUpdate.add(ord);

                    }else{
                        processNonExistingOrder(requestBody,requestBody.ORDER_ITEMS);
                    }
                }
            }

            //get the Product Id
            if(prodSkuSet.size() >0){
                for(Product2 prod : [Select Id, ProductCode,Name from Product2 where ProductCode IN: prodSkuSet]){
                    prodSkuToIdMap.put(prod.ProductCode,prod);
                }
            }


            //get the account id
            if(custCodeSet.size()>0){
                for(Account acc:[Select Id,AccountNumber,OwnerId from Account where AccountNumber IN: custCodeSet]){
                    custToAccIdMap.put(acc.AccountNumber,acc);
                }
            }

            //get contract order id and owner id
            if(contSoSet.size() > 0 || ordIdSet.size() > 0){
                for(Order__c ord:[Select Id,SO_Reference_Id__c,OwnerId from Order__c where (SO_Reference_Id__c IN: contSoSet and Order_Type__c='ZQC') OR ID IN:ordIdSet]){
                    if(contSoSet.size() > 0 && contSoSet.contains(ord.SO_Reference_Id__c)){
                        soToContMap.put(ord.SO_Reference_Id__c,ord.Id);
                    }
                    if(ordIdSet.size() > 0 && ordIdSet.contains(ord.Id)){
                        ordIdToOwnerMap.put(ord.Id,ord.OwnerId);
                    }
                }
            }

            //perform dml
            performDml();
            performOliDml();
            performSoDml();
            performDispatchDml();

            res.statusCode = 201;
            res.responseBody = Blob.valueOf(JSON.serialize(responseList));


            intMsg.Resp__c = res.responseBody.toString();

            integrationLogger.updateIntegrationLog(intMsg);
        }catch(Exception e){
           ExceptionLogger.logException(e);

            RestContext.response.statusCode = 500;
            RestContext.response.responseBody = Blob.valueOf('Error: Internal error occured ::' + e.getMessage());

            IntegrationLogger.logIntegration(null,RestContext.request.requestBody.toString(),RestContext.response.responseBody.toString(),'Sync',true,false,'OrderLifeCycleIntegration',true,'Order',null,'Exception','Failure');

        }
    }


    @TestVisible
    private static Order__c changeExistingOrder( Map<String, Object> headerMap){
        Order__c ord = new Order__c();

        for(String key:headerMap.keySet()){
            if(REQ_FIELDS_EXIST.contains(key) && (headerMap.get(key)==null || String.isBlank(headerMap.get(key).toString()))){
                InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'Field '+key+' cannot be blank.', null, headerMap.get('SALES_ORDER').toString());
                responseList.add(invRes);

                intMsg.status__c = 'Exception';
                intMsg.APIStatus__c = 'Failure';
                return null;
            }

            if(ordFieldMap.containskey(key)){
                Switch on ordFieldMap.get(key).Data_Type__c{
                    when 'Date'{
                        if(headerMap.get(key) != null && String.isNotBlank(headerMap.get(key).toString()) && headerMap.get(key).toString()!='null'){
                            ord.put(ordFieldMap.get(key).Salesforce_API_Name__c,date.valueOf(headerMap.get(key).toString()));
                        }
                    }
                    when 'Decimal'{
                        // SAP sends numbers as text (e.g. PO_NUMBER "12344321")
                        String decVal = headerMap.get(key) != null ? headerMap.get(key).toString().trim() : '';
                        ord.put(ordFieldMap.get(key).Salesforce_API_Name__c, String.isNotBlank(decVal) ? Decimal.valueOf(decVal) : null);
                    }
                    when else {
                        ord.put(ordFieldMap.get(key).Salesforce_API_Name__c,headerMap.get(key));
                    }
                }

            }
        }
        return ord;
    }

    @TestVisible
    private static List<Order_Line_Item__c> changeExistingOrderLineItem(InvoiceWrapperClass.InvoiceWrapper requestBody,Object itemBody){
        List<Order_Line_Item__c> oliLst = new List<Order_Line_Item__c>();
        System.debug('ORDER_ITEMS-->'+(List<InvoiceWrapperClass.ORDER_ITEMS>) JSON.deserialize(JSON.serialize(itemBody),List<InvoiceWrapperClass.ORDER_ITEMS>.class));
        for(InvoiceWrapperClass.ORDER_ITEMS  item : (List<InvoiceWrapperClass.ORDER_ITEMS>) JSON.deserialize(JSON.serialize(itemBody),List<InvoiceWrapperClass.ORDER_ITEMS>.class)){

            System.debug('ITEM-->'+item);
            Map<String, Object> itemMap = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(item));


            Order_Line_Item__c ordLineItm = new Order_Line_Item__c();

            for(String key:itemMap.keySet()){
                System.debug('Key-->'+key);
                System.debug('value-->'+itemMap.get(key));
                if(REQ_FIELDS_EXIST.contains(key) && (itemMap.get(key)==null || String.isBlank(itemMap.get(key).toString()))){
                    InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'Field '+key+' cannot be blank.', null, requestBody.SALES_ORDER.toString());
                    responseList.add(invRes);

                    intMsg.status__c = 'Exception';
                	intMsg.APIStatus__c = 'Failure';
                    return null;
                }

                if(String.isNotBlank(item.OLI_ID)){
                	if(orderLineFieldMap.containsKey(key)){
                        Switch on orderLineFieldMap.get(key).Data_Type__c{
                            when 'Date'{
                                if(itemMap.get(key) != null && String.isNotBlank(itemMap.get(key).toString()) && itemMap.get(key).toString()!='null'){
                                    ordLineItm.put(orderLineFieldMap.get(key).Salesforce_API_Name__c,date.valueOf(itemMap.get(key).toString()));
                                }
                            }
                            when else {
                                ordLineItm.put(orderLineFieldMap.get(key).Salesforce_API_Name__c,itemMap.get(key));
                            }
                        }
                	}
            	}

            }


            if(String.isNotBlank(item.OLI_ID)){
                String s = itemMap.get('MATERIAL_DES').toString().Left(16) ;
                ordLineItm.Sales_Product_SKU_Uniq__c = itemMap.get('SALES_ORDER').toString()+s+itemMap.get('ORDER_ITEM').toString();
                oliLst.add(ordLineItm);
            }


            if(String.isNotBlank(requestBody.ORDER_TYPE) && requestBody.ORDER_TYPE != 'ZQC'){
                soToUpsert.add(createSalesOrder(item,requestBody,false));
            } else{
                prodSkuSet.add(item.MATERIAL_DES);
                custCodeSet.add(item.CUSTOMER_CODE.toString());
            }

            if(String.isNotBlank(item.CUSTOMER_CODE)){
                soToCustCodeMap.put(requestBody.SALES_ORDER, item.CUSTOMER_CODE);
            }

            if(!item.DEL_ITEMS.isEmpty()){
                List<InvoiceWrapperClass.DEL_ITEMS>  delItmLst = (List<InvoiceWrapperClass.DEL_ITEMS>) JSON.deserialize(JSON.serialize(itemMap.get('DEL_ITEMS')),List<InvoiceWrapperClass.DEL_ITEMS>.class);
                createDispatch(item,delItmLst);
            }


        }

        return oliLst;
    }


    @TestVisible
    private static SalesOrder__c createSalesOrder(InvoiceWrapperClass.ORDER_ITEMS orderItem,InvoiceWrapperClass.InvoiceWrapper requestBody,Boolean isRepeat){

        SalesOrder__c salesOrder=new SalesOrder__c();
        SalesOrder.Name = 'PGP-'+requestBody.SALES_ORDER+'-'+orderItem.ORDER_ITEM;
        salesOrder.UOM__c = orderItem.UOM;
        salesOrder.ITEM_QTY__c = orderItem.ITEM_QTY;
        salesOrder.ORDER_ITEM__c=orderItem.ORDER_ITEM;
        salesOrder.Item_Status__c=orderItem.ITEM_STATUS;
        salesOrder.ITEM_QTY_BAL__c=orderItem.ITEM_QTY_BAL;
        salesOrder.MATERIAL_DES__c = orderItem.MATERIAL_DES;
        salesOrder.CUSTOMER_CODE__c=orderItem.CUSTOMER_CODE.toString();
        salesOrder.ORDER_ID__c = String.isNotBlank(orderItem.ORDER_ID) ? orderItem.ORDER_ID : null;
        salesOrder.OPP_CODE__c = String.isNotBlank(orderItem.OPP_CODE) ? orderItem.OPP_CODE : null;
        salesOrder.Opportunity__c = String.isNotBlank(orderItem.OPP_RECORDID) ? orderItem.OPP_RECORDID : null;
        SalesOrder.Plant__c = orderItem.PLANT;
        salesOrder.Division__c = requestBody.DIVISION;
        salesOrder.CONTRACT__c = requestBody.CONTRACT;
        salesOrder.Order_Type__c=requestBody.ORDER_TYPE;
        salesOrder.SALES_ORDER__c=requestBody.SALES_ORDER;
        salesOrder.ORDER_STATUS__c=requestBody.ORDER_STATUS;
        salesOrder.Sales_Document__c=requestBody.SALES_ORDER;
        salesOrder.SALES_ORDER_OLD__c = orderItem.SALES_ORDER_OLD;
        salesOrder.Distribution_Channel__c = requestBody.DISTR_CHANNEL;

        salesOrder.PO_DATE__c = String.isNotEmpty(requestbody.PO_DATE) ? Date.valueOf(requestbody.PO_DATE) : null;
        salesOrder.Repeat_Order__c = isRepeat;
         String s = orderItem.MATERIAL_DES.toString().Left(16) ;
        salesOrder.SalesOrderProductSku__c=  requestBody.SALES_ORDER.toString()+s+orderItem.ORDER_ITEM.toString();

        prodSkuSet.add(orderItem.MATERIAL_DES);
        custCodeSet.add(orderItem.CUSTOMER_CODE.toString());
        ordIdSet.add(salesOrder.ORDER_ID__c);

        return salesOrder;
    }

    @TestVisible
    private static void createDispatch(InvoiceWrapperClass.ORDER_ITEMS item,List<InvoiceWrapperClass.DEL_ITEMS>  delItmLst){
        List<Dispatch__c> dispatchLst = new List<Dispatch__c>();
        for(InvoiceWrapperClass.DEL_ITEMS  delItm : delItmLst){
            Map<String, Object> delMap = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(delItm));
            dispatchLst.add(DispatchSync.fromSap(delMap, dispatchFieldMap));
        }

        String s = item.MATERIAL_DES.toString().Left(16) ;
        dispatchToInsertMap.put(item.SALES_ORDER.toString()+s+item.ORDER_ITEM.toString(),dispatchLst);
    }

    @TestVisible
    private static void processNonExistingOrder(InvoiceWrapperClass.InvoiceWrapper requestBody,Object itemBody){
        for(InvoiceWrapperClass.ORDER_ITEMS  item : (List<InvoiceWrapperClass.ORDER_ITEMS>) JSON.deserialize(JSON.serialize(itemBody),List<InvoiceWrapperClass.ORDER_ITEMS>.class)){
            Map<String, Object> itemMap = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(item));

            for(String key:itemMap.keySet()){
                if(REQ_FIELDS_NONEXIST.contains(key) && (itemMap.get(key)==null || String.isBlank(itemMap.get(key).toString()))){
                    InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'Field '+key+' cannot be blank.', null, requestBody.SALES_ORDER.toString());
                    responseList.add(invRes);

                    intMsg.status__c = 'Exception';
                	intMsg.APIStatus__c = 'Failure';
                    return;
                }

            }

        	custCodeSet.add(itemMap.get('CUSTOMER_CODE').toString());
        	prodSkuSet.add(itemMap.get('MATERIAL_DES').toString());

            if(String.isNotBlank(item.CUSTOMER_CODE)){
                soToCustCodeMap.put(requestBody.SALES_ORDER, item.CUSTOMER_CODE);
            }

            soToUpsert.add(createSalesOrder(item,requestBody,true));

            if(!item.DEL_ITEMS.isEmpty()){
                List<InvoiceWrapperClass.DEL_ITEMS>  delItmLst = (List<InvoiceWrapperClass.DEL_ITEMS>) JSON.deserialize(JSON.serialize(itemMap.get('DEL_ITEMS')),List<InvoiceWrapperClass.DEL_ITEMS>.class);
                createDispatch(item,delItmLst);
            }


        }
    }


    private static void performDml(){

        if(ordToUpdate.size()>0){
            for(Order__c ord: ordToUpdate){
                String conSo = String.isNotEmpty(String.valueOf(ord.Contract_Order__c)) ? String.valueOf(ord.Contract_Order__c) : '';
                if(String.isNotBlank(conSo) && soToContMap.containsKey(conSo)){
                    ord.Contract_Order__c = soToContMap.get(conSo);
                }

                if(soToCustCodeMap.containsKey(ord.SO_Reference_Id__c) && custToAccIdMap.containsKey(soToCustCodeMap.get(ord.SO_Reference_Id__c))){
                    ord.Account__c = custToAccIdMap.get(soToCustCodeMap.get(ord.SO_Reference_Id__c)).Id;
                }
            }

             System.debug('ordToUpdate:::'+ordToUpdate);
            Database.SaveResult[] ordSrLst = Database.Update(ordToUpdate,false);
            for(Database.saveResult sr: ordSrLst){
                if(sr.isSuccess()){
                    InvoiceWrapperClass.InvoiceResponseWrapper invRes =new InvoiceWrapperClass.InvoiceResponseWrapper('success', 'Order Updated',sr.getId());
                    responseList.add(invRes);
                    intMsg.Upsert_Record_Ids__c +=  sr.getId()+ ';' ;
                }else {
                    intMsg.status__c = 'Exception';
                	intMsg.APIStatus__c = 'Failure';

                    for(Database.Error err : sr.getErrors()) {
                        InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'Error while updating the Order:'+err.getMessage(), null);
                        responseList.add(invRes);
                    }
                }

            }
        }
    }

    private static void performOliDml(){

        if(oliToUpdate.size() >0){
            for(Order_Line_Item__c oli: oliToUpdate){
                if(prodSkuToIdMap.containsKey(oli.Product_SKU__c)){
                    oli.Material__c = prodSkuToIdMap.get(oli.Product_SKU__c).Id;
                    oli.Item_Description__c = prodSkuToIdMap.get(oli.Product_SKU__c).Name;
                }
            }

            System.debug('oliToUpdate:::'+oliToUpdate);
            Database.SaveResult[] srLst = Database.Update(oliToUpdate,false);
            for(Integer i=0;i<oliToUpdate.size();i++){
                if(srLst[i].isSuccess()){
                     intMsg.Upsert_Record_Ids__c +=  srLst[i].getId()+ ';' ;
                    InvoiceWrapperClass.InvoiceResponseWrapper invRes =new InvoiceWrapperClass.InvoiceResponseWrapper('success', 'Order Line Item updated',srLst[i].getId());
                }else{
                    intMsg.status__c = 'Exception';
                	intMsg.APIStatus__c = 'Failure';

                    for(Database.Error err : srLst[i].getErrors()) {
                        InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'Error while updating the OrderLineItem:'+err.getMessage(), null);
                        responseList.add(invRes);
                    }
                }
            }
        }
    }


    private static void performSoDml(){

        if(soToUpsert.size() >0){
            for(SalesOrder__c so:soToUpsert){
                if(custToAccIdMap.size() >0 && custToAccIdMap.containsKey(so.CUSTOMER_CODE__c)){
                    so.Account__c = custToAccIdMap.get(so.CUSTOMER_CODE__c).Id;
                }

                String prodCode = so.MATERIAL_DES__c;
                if(prodSkuToIdMap.size() >0 && prodSkuToIdMap.containsKey(prodCode)){
                    so.Product__c = prodSkuToIdMap.get(prodCode).Id;
                    so.MATERIAL_DES__c = prodSkuToIdMap.get(prodCode).Name;
                }

                 String conSo = String.isNotEmpty(String.valueOf(so.CONTRACT__c)) ? String.valueOf(so.CONTRACT__c) : '';
                if(soToContMap.size() >0 && soToContMap.containsKey(conSo)){
                    so.Contract_Order__c = soToContMap.get(conSo);
                }


                if(ordIdToOwnerMap.size() >0 && ordIdToOwnerMap.containsKey(so.Order_Id__c)){
                    so.OwnerId = ordIdToOwnerMap.get(so.Order_Id__c);
                }else if(custToAccIdMap.size() >0 && custToAccIdMap.containsKey(so.CUSTOMER_CODE__c)){
                    so.OwnerId = custToAccIdMap.get(so.CUSTOMER_CODE__c).OwnerId;
                }
            }


        	System.debug('soToUpsert:::'+soToUpsert);

            // One SalesOrder per SO number (SALES_ORDER__c is unique, same key SalesOrderHandler uses);
            // its items live on SalesOrder_Line_Item__c. Keep one row per SO, remember every item's SKU for dispatch linking.
            Map<String, SalesOrder__c> soByNumber = new Map<String, SalesOrder__c>();
            Map<String, List<String>> skusBySoNumber = new Map<String, List<String>>();
            for (SalesOrder__c so : soToUpsert) {
                if (!soByNumber.containsKey(so.SALES_ORDER__c)) {
                    soByNumber.put(so.SALES_ORDER__c, so);
                    skusBySoNumber.put(so.SALES_ORDER__c, new List<String>());
                }
                skusBySoNumber.get(so.SALES_ORDER__c).add(so.SalesOrderProductSku__c);
            }
            List<SalesOrder__c> soRows = soByNumber.values();
            Database.UpsertResult[] soSrLst =  Database.Upsert(soRows, SalesOrder__c.Fields.SALES_ORDER__c, false);
            for (Integer i =0 ; i<soSrLst.size(); i++) {
                if (soSrLst[i].isSuccess()) {
                    for (String sku : skusBySoNumber.get(soRows[i].SALES_ORDER__c)) {
                        if (dispatchToInsertMap.containsKey(sku)) {
                            for (Dispatch__c dispatch : dispatchToInsertMap.get(sku)) {
                                dispatch.SalesOrder__c = soSrLst[i].getId();
                                dispatch.OwnerId = soRows[i].OwnerId;
                                dispatchToInsert.add(dispatch);
                            }
                        }
                    }

                    intMsg.Upsert_Record_Ids__c +=  soSrLst[i].getId()+ ';' ;
                    InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('success', 'SO upserted',soSrLst[i].getId());
                    responseList.add(invRes);
                }
                else {
                    intMsg.status__c = 'Exception';
                	intMsg.APIStatus__c = 'Failure';

                    for(Database.Error err : soSrLst[i].getErrors()) {
                        InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'Error while upserting the SO:'+err.getMessage(), null);
                        responseList.add(invRes);
                    }
                }
            }
        }
    }

     @TestVisible
    private static void performDispatchDml(){
        System.debug('dispatchToInsert:::'+dispatchToInsert);
        if(dispatchToInsert.size() >0){
            Schema.SObjectField f = Dispatch__c.Fields.DispatchUniqId__c;
            Database.UpsertResult[] dispSrLst =  Database.Upsert(dispatchToInsert,f,false);
            for (Database.UpsertResult sr:dispSrLst) {
                if (sr.isSuccess()) {

                    intMsg.Upsert_Record_Ids__c +=  sr.getId()+ ';' ;
                    InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('success', 'Dispatch Created',sr.getId());
                    responseList.add(invRes);
                }
                else {
                    intMsg.status__c = 'Exception';
                	intMsg.APIStatus__c = 'Failure';

                    for(Database.Error err : sr.getErrors()) {
                        InvoiceWrapperClass.InvoiceResponseWrapper invRes = new InvoiceWrapperClass.InvoiceResponseWrapper('error', 'Error while creating the dispatch:'+err.getMessage(), null);
                        responseList.add(invRes);
                    }
                }
            }
        }
    }

    private static void getFieldMap(){
        for (FieldsMapping__c invFieldsMapping : [select Id,Data_Type__c, Salesforce_API_Name__c, SAP_Api_Name__c, Salesforce_Object__c from FieldsMapping__c where Salesforce_Object__c IN ('Order','OrderLineItem','Invoice','Dispatch')]){
            switch on invFieldsMapping.Salesforce_Object__c{
                when 'Order'{
                    ordFieldMap.put(invFieldsMapping.SAP_Api_Name__c,invFieldsMapping);
                }
                when 'OrderLineItem'{
                    orderLineFieldMap.put(invFieldsMapping.SAP_Api_Name__c,invFieldsMapping);
                }
                when 'Dispatch'{
                    dispatchFieldMap.put(invFieldsMapping.SAP_Api_Name__c,invFieldsMapping);
                }
            }

        }
    }
}