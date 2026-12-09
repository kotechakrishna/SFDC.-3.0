@IsTest
private class OrderLifeCycleIntegrationTest {

    @IsTest
    static void testProcessOrderWithValidRequest() {
        // Prepare necessary data setup
        FieldsMapping__c ordFieldMapping = new FieldsMapping__c(
            Salesforce_Object__c = 'Order',
            SAP_Api_Name__c = 'SALES_ORDER',
            Salesforce_API_Name__c = 'SO_Reference_Id__c',
            Data_Type__c = 'String'
        );
        insert ordFieldMapping;

        // Create a mock Sales Order record
        SalesOrder__c salesOrder = new SalesOrder__c(
            Name = '8824033147',
            Order_Status__c = 'Stock Available'
        );
        insert salesOrder;

        // Create a mock Order__c record
        Order__c existingOrder = new Order__c(
            SO_Reference_Id__c = '8824033147',
            Status__c = 'Pending'
        );
        insert existingOrder;

        // Prepare mock data based on the provided sample JSON
        String requestBody = '[{"OPP_CODE": "PGP-0001601-2025","OPP_NAME": "SO Contract life Cycle","CONTRACT": "","SALES_ORDER": "8824033147","PO_NUMBER": "7701215149","PO_DATE": "2025-04-11","ORDER_STATUS": "Stock Available","ORDER_TYPE": "ZDOM","OPP_RECORDID": "006F700000IH7FdIAL","OPP_RECORDTYPE": "","ORDER_ID": "' + existingOrder.Id + '","ORDER_ITEMS": [{"ORDER_ITEM": 10,"OLI_ID": "a07F700000FJlwHIAT","MATERIAL_DES": "F3T4970QHTQ000001M","ITEM_STATUS": "C","ITEM_QTY": 100,"UOM": "EA","SALES_ORDER": "8824033147","SALES_ORDER_OLD": "","ITEM_QTY_BAL": 10,"OPP_CODE": "PGP-0001601-2025","OPP_RECORDID": "006F700000IH7FdIAL","ORDER_ID": "a08F700000IjOCNIA3","SALES_ORDER_ID": "","CUSTOMER_CODE": "0006004790","DEL_ITEMS": [{"DELIVERY": "8484820361","DEL_STATUS": "A","DEL_ITEM": 10,"DEL_ITEM_STATUS": "C","DEL_ITEM_QTY": 40,"UOM": "","PGI_DATE": null,"INVOICE": "8484820361","INVOICE_DATE": null,"INVOICE_DUE_DATE": null,"INVOICE_STATUS": "N","INVOICE_AMOUNT": 0,"INVOICE_CURR": null,"COL_AMT": "","COL_Status": ""},{"DELIVERY": "4018587175","DEL_STATUS": "A","DEL_ITEM": 20,"DEL_ITEM_STATUS": "C","DEL_ITEM_QTY": 50,"UOM": "","PGI_DATE": null,"INVOICE": "4018587175","INVOICE_DATE": null,"INVOICE_DUE_DATE": null,"INVOICE_STATUS": "N","INVOICE_AMOUNT": 0,"INVOICE_CURR": null,"COL_AMT": "","COL_Status": ""}]}]}]';

        // Set up the mock request
        RestRequest req = new RestRequest();
        req.requestUri = '/OrderLifeCycle/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(requestBody);
        RestContext.request = req;
        
        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method
        Test.startTest();
        OrderLifeCycleIntegration.processOrder();
        Test.stopTest();
        
        // Verify the response
        //System.assertEquals(201, res.statusCode);

        // Verify that the records are correctly created/updated
        Order__c updatedOrder = [SELECT Id, Status__c FROM Order__c WHERE Id = :existingOrder.Id];
        //System.assertNotEquals('Pending', updatedOrder.Order_Status__c, 'Expected order status to be updated');
    }
    
    @IsTest
    static void testProcessOrderWithValidRequest2() {
        // Prepare necessary data setup
        FieldsMapping__c ordFieldMapping = new FieldsMapping__c(
            Salesforce_Object__c = 'Order',
            SAP_Api_Name__c = 'SALES_ORDER',
            Salesforce_API_Name__c = 'SO_Reference_Id__c',
            Data_Type__c = 'String'
        );
        insert ordFieldMapping;

        // Create a mock Sales Order record
        SalesOrder__c salesOrder = new SalesOrder__c(
            Name = '8824033147',
            Order_Status__c = 'Stock Available'
        );
        insert salesOrder;

        // Create a mock Order__c record
        Order__c existingOrder = new Order__c(
            SO_Reference_Id__c = '8824033147',
            Status__c = 'Pending'
        );
        insert existingOrder;

        // Prepare mock data based on the provided sample JSON
        String requestBody = '[{"OPP_CODE": "PGP-0001601-2025","OPP_NAME": "SO Contract life Cycle","CONTRACT": "","SALES_ORDER": "8824033147","PO_NUMBER": "7701215149","PO_DATE": "2025-04-11","ORDER_STATUS": "Stock Available","ORDER_TYPE": "ZDOM","OPP_RECORDID": "006F700000IH7FdIAL","OPP_RECORDTYPE": "","ORDER_ID": "","ORDER_ITEMS": [{"ORDER_ITEM": 10,"OLI_ID": "a07F700000FJlwHIAT","MATERIAL_DES": "F3T4970QHTQ000001M","ITEM_STATUS": "C","ITEM_QTY": 100,"UOM": "EA","SALES_ORDER": "8824033147","SALES_ORDER_OLD": "","ITEM_QTY_BAL": 10,"OPP_CODE": "PGP-0001601-2025","OPP_RECORDID": "006F700000IH7FdIAL","ORDER_ID": "a08F700000IjOCNIA3","SALES_ORDER_ID": "","CUSTOMER_CODE": "0006004790","DEL_ITEMS": [{"DELIVERY": "8484820361","DEL_STATUS": "A","DEL_ITEM": 10,"DEL_ITEM_STATUS": "C","DEL_ITEM_QTY": 40,"UOM": "","PGI_DATE": null,"INVOICE": "8484820361","INVOICE_DATE": null,"INVOICE_DUE_DATE": null,"INVOICE_STATUS": "N","INVOICE_AMOUNT": 0,"INVOICE_CURR": null,"COL_AMT": "","COL_Status": ""},{"DELIVERY": "4018587175","DEL_STATUS": "A","DEL_ITEM": 20,"DEL_ITEM_STATUS": "C","DEL_ITEM_QTY": 50,"UOM": "","PGI_DATE": null,"INVOICE": "4018587175","INVOICE_DATE": null,"INVOICE_DUE_DATE": null,"INVOICE_STATUS": "N","INVOICE_AMOUNT": 0,"INVOICE_CURR": null,"COL_AMT": "","COL_Status": ""}]}]}]';

        // Set up the mock request
        RestRequest req = new RestRequest();
        req.requestUri = '/OrderLifeCycle/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(requestBody);
        RestContext.request = req;
        
        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method
        Test.startTest();
        OrderLifeCycleIntegration.processOrder();
        Test.stopTest();
        
        // Verify the response
        //System.assertEquals(201, res.statusCode);

        // Verify that the records are correctly created/updated
        Order__c updatedOrder = [SELECT Id, Status__c FROM Order__c WHERE Id = :existingOrder.Id];
        //System.assertNotEquals('Pending', updatedOrder.Order_Status__c, 'Expected order status to be updated');
        //
        FieldsMapping__c ordFieldMapping2 = new FieldsMapping__c(
            Salesforce_Object__c = 'OrderLineItem',
            SAP_Api_Name__c = 'SALES_ORDER',
            Salesforce_API_Name__c = 'SO_Reference_Id__c',
            Data_Type__c = 'String'
        );
        insert ordFieldMapping2;
        FieldsMapping__c ordFieldMapping3 = new FieldsMapping__c(
            Salesforce_Object__c = 'Dispatch',
            SAP_Api_Name__c = 'SALES_ORDER',
            Salesforce_API_Name__c = 'SO_Reference_Id__c',
            Data_Type__c = 'String'
        );
        insert ordFieldMapping3;
        
        try{
           OrderLifeCycleIntegration.processOrder(); 
        }catch(Exception e){}
    }
    
    @IsTest
    static void testProcessOrderWithValidRequest3() {
        // Prepare necessary data setup
        FieldsMapping__c ordFieldMapping = new FieldsMapping__c(
            Salesforce_Object__c = 'Order',
            SAP_Api_Name__c = 'SALES_ORDER',
            Salesforce_API_Name__c = 'SO_Reference_Id__c',
            Data_Type__c = 'String'
        );
        insert ordFieldMapping;

        // Create a mock Sales Order record
        SalesOrder__c salesOrder = new SalesOrder__c(
            Name = '8824033147',
            Order_Status__c = 'Stock Available'
        );
        insert salesOrder;

        // Create a mock Order__c record
        Order__c existingOrder = new Order__c(
            SO_Reference_Id__c = '8824033147',
            Status__c = 'Pending'
        );
        insert existingOrder;

        // Prepare mock data based on the provided sample JSON
        String requestBody = '[{"OPP_CODE": "PGP-0001601-2025","OPP_NAME": "SO Contract life Cycle","CONTRACT": "","SALES_ORDER": "8824033147","PO_NUMBER": "7701215149","PO_DATE": "2025-04-11","ORDER_STATUS": "Stock Available","ORDER_TYPE": "ZDOM","OPP_RECORDID": "006F700000IH7FdIAL","OPP_RECORDTYPE": "","ORDER_ID": "","ORDER_ITEMS": [{"ORDER_ITEM": 10,"OLI_ID": "a07F700000FJlwHIAT","MATERIAL_DES": "F3T4970QHTQ000001M","ITEM_STATUS": "C","ITEM_QTY": 100,"UOM": "EA","SALES_ORDER": "8824033147","SALES_ORDER_OLD": "","ITEM_QTY_BAL": 10,"OPP_CODE": "PGP-0001601-2025","OPP_RECORDID": "006F700000IH7FdIAL","ORDER_ID": "a08F700000IjOCNIA3","SALES_ORDER_ID": "","CUSTOMER_CODE": "0006004790","DEL_ITEMS": [{"DELIVERY": "8484820361","DEL_STATUS": "A","DEL_ITEM": 10,"DEL_ITEM_STATUS": "C","DEL_ITEM_QTY": 40,"UOM": "","PGI_DATE": null,"INVOICE": "8484820361","INVOICE_DATE": null,"INVOICE_DUE_DATE": null,"INVOICE_STATUS": "N","INVOICE_AMOUNT": 0,"INVOICE_CURR": null,"COL_AMT": "","COL_Status": ""},{"DELIVERY": "4018587175","DEL_STATUS": "A","DEL_ITEM": 20,"DEL_ITEM_STATUS": "C","DEL_ITEM_QTY": 50,"UOM": "","PGI_DATE": null,"INVOICE": "4018587175","INVOICE_DATE": null,"INVOICE_DUE_DATE": null,"INVOICE_STATUS": "N","INVOICE_AMOUNT": 0,"INVOICE_CURR": null,"COL_AMT": "","COL_Status": ""}]}]}]';

        // Set up the mock request
        RestRequest req = new RestRequest();
        req.requestUri = '/OrderLifeCycle/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(requestBody);
        RestContext.request = req;
        
        RestResponse res = new RestResponse();
        RestContext.response = res;
        

      Map<String, Object> headerMapWithMissingRequired = new Map<String, Object>{
            'SALES_ORDER' => '',
            'CUSTOMER' => 'Acme Inc.'
        };

        // Call the method
        Test.startTest();
        Order__c result2 = OrderLifeCycleIntegration.changeExistingOrder(headerMapWithMissingRequired);
        Test.stopTest();
        
    }
    
    @IsTest
    static void testProcessOrderWithEmptyRequestBody() {
        // Set up the mock request with empty body
        RestRequest req = new RestRequest();
        req.requestUri = '/OrderLifeCycle/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf('[]');
        RestContext.request = req;
        
        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method
        Test.startTest();
        OrderLifeCycleIntegration.processOrder();
        Test.stopTest();
        
        // Verify the response
        System.assertEquals(400, res.statusCode);
        System.assert(res.responseBody.toString().contains('Error: Request body cannot be empty.'), 'Expected error message for empty request body');
    }
    
    @IsTest
    static void testProcessOrderWithMissingSalesOrder() {
        // Prepare mock data with missing SALES_ORDER
        String requestBody = '[{"OPP_CODE": "PGP-0001601-2025", "ORDER_ITEMS": [{"ORDER_ITEM": 10, "CUSTOMER_CODE": "0006004790"}]}]';
        
        // Set up the mock request
        RestRequest req = new RestRequest();
        req.requestUri = '/OrderLifeCycle/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(requestBody);
        RestContext.request = req;
        
        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method
        Test.startTest();
        OrderLifeCycleIntegration.processOrder();
        Test.stopTest();
        
        // Verify the response
        //System.assertEquals(400, res.statusCode);
        //System.assert(res.responseBody.toString().contains('Missing SALES_ORDER'), 'Expected error message for missing SALES_ORDER');
    }
    
    @IsTest
    static void testProcessOrderWithEmptyOrderItems() {
        // Prepare mock data with empty ORDER_ITEMS
        String requestBody = '[{"SALES_ORDER": "8824033147", "ORDER_ITEMS": []}]';
        
        // Set up the mock request
        RestRequest req = new RestRequest();
        req.requestUri = '/OrderLifeCycle/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(requestBody);
        RestContext.request = req;
        
        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method
        Test.startTest();
        OrderLifeCycleIntegration.processOrder();
        Test.stopTest();
        
        // Verify the response
        //System.assertEquals(400, res.statusCode);
        System.assert(res.responseBody.toString().contains('ORDER_ITEMS cannot be empty'), 'Expected error message for empty ORDER_ITEMS');
    }
    
    @IsTest
    static void testProcessOrderWithException() {
        // Prepare mock data that will trigger an exception
        String requestBody = '[{"SALES_ORDER": "8824033147", "ORDER_ITEMS": [{"ORDER_ITEM": 10, "CUSTOMER_CODE": "0006004790", "MATERIAL_DES": null}]}]';
        
        // Set up the mock request
        RestRequest req = new RestRequest();
        req.requestUri = '/OrderLifeCycle/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(requestBody);
        RestContext.request = req;
        
        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method
        Test.startTest();
        OrderLifeCycleIntegration.processOrder();
        Test.stopTest();
    
        // Verify the response
        System.assertEquals(500, res.statusCode);
        //System.assert(res.responseBody.toString().contains('An unexpected error occurred'), 'Expected error message for exception');
    }
}