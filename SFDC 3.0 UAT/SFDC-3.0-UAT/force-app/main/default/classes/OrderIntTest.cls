@isTest
public class OrderIntTest {

    @testSetup
    static void setupTestData() {
        // Insert necessary FieldsMapping__c records
        insert new FieldsMapping__c(
            Salesforce_Object__c = 'Order',
            Salesforce_API_Name__c = 'Order_Date__c',
            SAP_Api_Name__c = 'OrderDate',
            Data_Type__c = 'Date'
        );

        insert new FieldsMapping__c(
            Salesforce_Object__c = 'Order',
            Salesforce_API_Name__c = 'Order_Amount__c',
            SAP_Api_Name__c = 'OrderAmount',
            Data_Type__c = 'Decimal'
        );

        // Add other mappings as necessary

        // Insert a test account with Country
        Account testAccount = new Account(Name = 'Test Account', AccountNumber = '123', BillingCountry = 'USA');
        insert testAccount;

        // Insert a test opportunity with Country
        Opportunity testOpportunity = new Opportunity(
            Name = 'Test Opportunity',
            CloseDate = Date.today(),
            StageName = 'Prospecting',
            AccountId = testAccount.Id
            //Country__c = 'USA' // Assuming there's a custom field for country
        );
        insert testOpportunity;

        // Insert a test order related to the opportunity with Country
        Order__c testOrder = new Order__c(
            Opportunity__c = testOpportunity.Id,
            SO_Reference_Id__c = 'SO123',
            isPrimary__c = true,
            Sales_Org__c = '1100'
            //Country__c = 'USA' // Assuming there's a custom field for country
        );
        insert testOrder;
    }

    @isTest
    static void testUpdateOrderSuccess() {
        // Prepare mock data
        Opportunity opp = [SELECT Id FROM Opportunity WHERE Name = 'Test Opportunity' LIMIT 1];
        Order__c existingOrder = [SELECT Id FROM Order__c WHERE Opportunity__c = :opp.Id LIMIT 1];

        // Mock REST request
        RestRequest req = new RestRequest();
        RestResponse res = new RestResponse();
        RestContext.request = req;
        RestContext.response = res;

        // Correctly initialize OrderUpdateWrapper.Order with Country
        List<OrderUpdateWrapper.Order> orders = new List<OrderUpdateWrapper.Order>();
        OrderUpdateWrapper.Order order = new OrderUpdateWrapper.Order();
        order.SALES_ORDER = 'SO123';
        order.OPP_RECORDID = opp.Id;
        order.ORDER_ID = existingOrder.Id;
        order.PO_NUMBER = 'PO123';
        //order.COUNTRY = 'USA'; // Include country
        order.ORDER_ITEMS = new List<OrderUpdateWrapper.ORDER_ITEMS>();
        OrderUpdateWrapper.ORDER_ITEMS item = new OrderUpdateWrapper.ORDER_ITEMS();
        item.MATERIAL_DES = '100 ML Cola-EB65-TEST';
        item.ITEM_QTY = 20;
        item.ORDER_ID = existingOrder.Id;
        //item.COUNTRY = 'USA'; // Include country
        order.ORDER_ITEMS.add(item);
        orders.add(order);

        req.requestBody = Blob.valueOf(JSON.serialize(orders));
        req.httpMethod = 'PATCH';

        // Act
        Test.startTest();
        OrderInt.updateOrder();
        Test.stopTest();

        // Assert
        System.assertEquals(200, res.statusCode, 'Response status should be 200 for successful update');
        List<OrderWrapper.OrderResponseWrapper> responses = (List<OrderWrapper.OrderResponseWrapper>) JSON.deserialize(res.responseBody.toString(), List<OrderWrapper.OrderResponseWrapper>.class);
        System.assert(responses.size() > 0, 'Response should contain order update results');
        for (OrderWrapper.OrderResponseWrapper response : responses) {
            System.assertEquals('success', response.status, 'Order update should be successful');
        }
    }

    @isTest
    static void testUpdateOrderMissingFields() {
        // Prepare mock data with missing fields
        Opportunity opp = [SELECT Id FROM Opportunity WHERE Name = 'Test Opportunity' LIMIT 1];

        // Mock REST request
        RestRequest req = new RestRequest();
        RestResponse res = new RestResponse();
        RestContext.request = req;
        RestContext.response = res;

        // Initialize OrderUpdateWrapper.Order with missing ORDER_ID and Country
        List<OrderUpdateWrapper.Order> orders = new List<OrderUpdateWrapper.Order>();
        OrderUpdateWrapper.Order order = new OrderUpdateWrapper.Order();
        order.SALES_ORDER = 'SO123';
        order.OPP_RECORDID = opp.Id;
        order.PO_NUMBER = 'PO123';
        // Missing ORDER_ID and COUNTRY
        orders.add(order);

        req.requestBody = Blob.valueOf(JSON.serialize(orders));
        req.httpMethod = 'PATCH';

        // Act
        Test.startTest();
        OrderInt.updateOrder();
        Test.stopTest();

        // Assert
        System.assertEquals(400, res.statusCode, 'Response status should be 400 for missing fields');
        String responseMessage = res.responseBody.toString();
        System.assert(responseMessage.contains('Error updating orders'), 'Response should contain error message for missing fields');
    }

    @isTest
    static void testUpdateOrderInvalidData() {
        // Prepare mock data with invalid data
        Opportunity opp = [SELECT Id FROM Opportunity WHERE Name = 'Test Opportunity' LIMIT 1];

        // Mock REST request
        RestRequest req = new RestRequest();
        RestResponse res = new RestResponse();
        RestContext.request = req;
        RestContext.response = res;

        // Initialize OrderUpdateWrapper.Order with invalid PO_NUMBER and Country
        List<OrderUpdateWrapper.Order> orders = new List<OrderUpdateWrapper.Order>();
        OrderUpdateWrapper.Order order = new OrderUpdateWrapper.Order();
        order.SALES_ORDER = 'SO123';
        order.OPP_RECORDID = opp.Id;
        order.ORDER_ID = 'InvalidOrderId'; // Invalid ORDER_ID
        order.PO_NUMBER = 'InvalidPO'; // Invalid PO_NUMBER
        //order.COUNTRY = 'InvalidCountry'; // Invalid Country
        orders.add(order);

        req.requestBody = Blob.valueOf(JSON.serialize(orders));
        req.httpMethod = 'PATCH';

        // Act
        Test.startTest();
        OrderInt.updateOrder();
        Test.stopTest();

        // Assert
        System.assertEquals(400, res.statusCode, 'Response status should be 400 for invalid data');
        String responseMessage = res.responseBody.toString();
        System.assert(responseMessage.contains('Error updating orders'), 'Response should contain error message for invalid data');
    }
}