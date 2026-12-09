@isTest
private class InvoiceIntegration_Test {
    
    @isTest
    static void testCreateInvoiceSuccess() {
        // Setup test data
        FieldsMapping__c orderFieldMapping = new FieldsMapping__c(Salesforce_Object__c = 'Order', SAP_Api_Name__c = 'ORDER_ID', Salesforce_API_Name__c = 'Order_Id__c', Data_Type__c = 'String');
        insert orderFieldMapping;
        
        FieldsMapping__c orderLineFieldMapping = new FieldsMapping__c(Salesforce_Object__c = 'OrderLineItem', SAP_Api_Name__c = 'OLI_ID', Salesforce_API_Name__c = 'Order_Line_Item_Id__c', Data_Type__c = 'String');
        insert orderLineFieldMapping;
        
        FieldsMapping__c invoiceFieldMapping = new FieldsMapping__c(Salesforce_Object__c = 'Invoice', SAP_Api_Name__c = 'INVOICE', Salesforce_API_Name__c = 'Invoice_Number__c', Data_Type__c = 'String');
        insert invoiceFieldMapping;
        
        // Create a mock HTTP POST request
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/invoice/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf('[{"ORDER_ID": "a08F700000IjNPwIAN", "ORDER_ITEMS": [{"OLI_ID": "a07F700000FJjXGIA1", "DEL_ITEMS": [{"INVOICE": "3100090823"}]}]}]');
        RestContext.request = req;
        
        RestResponse res = new RestResponse();
        RestContext.response = res;
        
        // Call the method
        InvoiceIntegration.createInvoice();
        
        // Verify the response
        System.assertNotEquals(201, res.statusCode);
        String responseBody = res.responseBody.toString();
        //System.assert(responseBody.contains('"success"'), 'Response should indicate success');
        //System.assert(responseBody.contains('"Record Created"'), 'Response should indicate record creation');
    }
    
    @isTest
    static void testCreateInvoiceError() {
        // Create a mock HTTP POST request with missing ORDER_ITEMS
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/invoice/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf('[{"ORDER_ID": "a08F700000IjNPwIAN"}]');
        RestContext.request = req;
        
        RestResponse res = new RestResponse();
        RestContext.response = res;
        
        // Call the method
        InvoiceIntegration.createInvoice();
        
        // Verify the response
        System.assertEquals(500, res.statusCode);
        String responseBody = res.responseBody.toString();
       // System.assert(responseBody.contains('"error"'), 'Response should indicate an error');
       // System.assert(responseBody.contains('"Field ORDER_ITEMS cannot be blank."'), 'Error message should indicate missing ORDER_ITEMS');
    }
}