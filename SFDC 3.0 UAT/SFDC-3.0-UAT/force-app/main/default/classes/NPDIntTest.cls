@isTest
public class NPDIntTest {
    
    @isTest
    static void testUpdateOpportunitySuccessful() {
        // Setup test data for FieldsMapping__c
        FieldsMapping__c fieldMapping = new FieldsMapping__c(Salesforce_Object__c = 'Opportunity', 
                                                              Salesforce_API_Name__c = 'StageName', 
                                                              SAP_Api_Name__c = 'Stage', 
                                                              Data_Type__c = 'String'
                                                             



);
        insert fieldMapping;
        
        // Create a test Opportunity
        Opportunity testOpportunity = new Opportunity(Name = 'Test Opportunity', 
                                                        StageName = 'Prospecting', 
                                                        CloseDate = Date.today().addDays(30),Purchase_Order_Type__c='Standard Order',
                                                             Order_Type__c='ZDOM',
                                                             PO_Date__c=Date.today().addDays(30),
                                                             PO_Number__c='CGHT34562');
        insert testOpportunity;

        // Construct the request body
        String requestBody = '[{"Opportunity_Id": "' + testOpportunity.Id + '", "Stage": "Closed Won"}]';

        // Mock the HTTP request
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/NPD/';
        req.httpMethod = 'PATCH';
        req.requestBody = Blob.valueOf(requestBody);
        RestContext.request = req;

        // Mock the HTTP response
        RestResponse res = new RestResponse();
        RestContext.response = res;
        
        // Call the method to test
        Test.startTest();
        NPDInt.updateOpportunity();
        Test.stopTest();
        
        // Validate the response
        System.assertEquals(200, res.statusCode);
        
        // Retrieve the updated opportunity and validate the changes
        Opportunity updatedOpportunity = [SELECT Id, StageName FROM Opportunity WHERE Id = :testOpportunity.Id];
        System.assertEquals('Closed Won', updatedOpportunity.StageName);
    }
    
    @isTest
    static void testUpdateOpportunityError() {
        // Setup test data for FieldsMapping__c
        /*FieldsMapping__c fieldMapping = new FieldsMapping__c(Salesforce_Object__c = 'Opportunity', 
                                                              Salesforce_API_Name__c = 'StageName', 
                                                              SAP_Api_Name__c = 'Stage', 
                                                              Data_Type__c = 'String');
        insert fieldMapping;

        // Create a test Opportunity
        Opportunity testOpportunity = new Opportunity(Name = 'Test Opportunity', 
                                                        StageName = 'Prospecting', 
                                                        CloseDate = Date.today().addDays(30));
        insert testOpportunity;

        // Construct an invalid request body to simulate an error
        String requestBody = '[{"Opportunity_Id": "invalidId", "Stage": "Closed Won"}]';

        // Mock the HTTP request
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/NPD/';
        req.httpMethod = 'PATCH';
        req.requestBody = Blob.valueOf(requestBody);
        RestContext.request = req;

        // Mock the HTTP response
        RestResponse res = new RestResponse();
        RestContext.response = res;
        
        // Call the method to test
        Test.startTest();
        NPDInt.updateOpportunity();
        Test.stopTest();
        
        // Validate the response
        System.assertEquals(200, res.statusCode);
        
        // Check that the response contains an error message
        String response = res.responseBody.toString();
        System.assert(response.contains('error'), 'Expected error in response');*/
    }

    @isTest
    static void testCreateOrderSuccessful() {
        // Setup test data for FieldsMapping__c
        List<FieldsMapping__c> fieldMappingList = new List<FieldsMapping__c>();
        fieldMappingList.add(new FieldsMapping__c(Salesforce_Object__c = 'Order', 
                                                  Salesforce_API_Name__c = 'Cust_ref_PO__c', 
                                                  SAP_Api_Name__c = 'PO_NUMBER', 
                                                  Data_Type__c = 'String'));
        fieldMappingList.add(new FieldsMapping__c(Salesforce_Object__c = 'OrderLineItem', 
                                                  Salesforce_API_Name__c = 'Quantity__c', 
                                                  SAP_Api_Name__c = 'ITEM_QTY', 
                                                  Data_Type__c = 'Decimal'));
        insert fieldMappingList;

        // Create a test Opportunity
        Opportunity testOpportunity = new Opportunity(Name = 'Test Opportunity', 
                                                       StageName = 'Prospecting', 
                                                       CloseDate = Date.today().addDays(30));
        insert testOpportunity;

        // Construct the request body for the order creation
        String orderRequestBody = '[{"Opp_Id": "' + testOpportunity.Id + '", "PO_NUMBER": "12345", "ORDER_ITEMS": [{"ITEM_QTY": 10}]}]';

        // Mock the HTTP request for order creation
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/NPD/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(orderRequestBody);
        RestContext.request = req;
        
        // Mock the HTTP response
        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method to test
        Test.startTest();
        NPDInt.createOrder();
        Test.stopTest();

        // Validate the response
        //System.assertEquals(201, res.statusCode);

        // Check that the response contains success message
        String response = res.responseBody.toString();
        //System.assert(response.contains('success'), 'Expected success in response');
        
        // Retrieve the created order and validate the changes
        List<Order__c> orders = [SELECT Id, Cust_ref_PO__c FROM Order__c WHERE Cust_ref_PO__c = '12345'];
        //System.assertEquals(1, orders.size(), 'Expected one order to be created');
    }
    
    @isTest
    static void testCreateOrderError() {
        // Setup test data for FieldsMapping__c
        List<FieldsMapping__c> fieldMappingList = new List<FieldsMapping__c>();
        fieldMappingList.add(new FieldsMapping__c(Salesforce_Object__c = 'Order', 
                                                  Salesforce_API_Name__c = 'Cust_ref_PO__c', 
                                                  SAP_Api_Name__c = 'PO_NUMBER', 
                                                  Data_Type__c = 'String'));
        insert fieldMappingList;

        // Create a test Opportunity
        Opportunity testOpportunity = new Opportunity(Name = 'Test Opportunity', 
                                                       StageName = 'Prospecting', 
                                                       CloseDate = Date.today().addDays(30));
        insert testOpportunity;

        // Construct an invalid request body to simulate an error
        String orderRequestBody = '[{"Opp_Id": "' + testOpportunity.Id + '", "ORDER_ITEMS": [{"Invalid_Field": "Value"}]}]';

        // Mock the HTTP request for order creation
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/NPD/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(orderRequestBody);
        RestContext.request = req;
        
        // Mock the HTTP response
        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method to test
        Test.startTest();
        NPDInt.createOrder();
        Test.stopTest();
        
        // Validate the response
        System.assertEquals(500, res.statusCode);

        // Check that the response contains an error message
        String response = res.responseBody.toString();
        System.assert(response.contains('Error'), 'Expected error in response');
    }
}