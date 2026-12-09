@isTest
public class OrderToSAPHandlerTest {

    @isTest
    static void testHandleOrderInsert() {
        // Arrange: Create a list of test orders
        Order__c testOrder = new Order__c(Sales_Org__c='1100',  SO_Reference_Id__c = 'SO123', isPrimary__c = true);
        insert testOrder;
        
        // Mock REST request
        RestRequest req = new RestRequest();
        RestResponse res = new RestResponse();
        RestContext.request = req;
        RestContext.response = res;
        
        // Correctly initialize OrderUpdateWrapper.Order
        List<OrderUpdateWrapper.Order> orders = new List<OrderUpdateWrapper.Order>();
        OrderUpdateWrapper.Order order = new OrderUpdateWrapper.Order();
        order.SALES_ORDER = 'SO123';
      //  order.OPP_RECORDID = opp.Id;
        order.ORDER_ID = testOrder.Id;
        order.PO_NUMBER = 'PO123';
        // Add other fields as appropriate
        orders.add(order);
        
        req.requestBody = Blob.valueOf(JSON.serialize(orders));
        req.httpMethod = 'PATCH';
        
        
        
        
        // Mocking the SAPIntegration.postOrderToSAP method to prevent actual callouts
        // You will need a mock implementation of the HTTP callouts.
        //Test.setMock(HttpCalloutMock.class, new SAPIntegrationMock());

        // Act: Call the handleOrderInsert method using the list of new test orders
        Test.startTest();
        insert testOrder;  // This triggers the handleOrderInsert method after insertion
        Test.stopTest();

    }
}