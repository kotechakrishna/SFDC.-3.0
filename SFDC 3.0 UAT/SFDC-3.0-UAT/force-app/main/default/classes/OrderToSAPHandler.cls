public class OrderToSAPHandler {
    public static void handleOrderInsert(List<Order__c> newOrders) {
        // Call the SAPIntegration.postOrderToSAP method for each new order
        for (Order__c order : newOrders) {
            SAPIntegration.postOrderToSAP(order.Id);
            
        }
    }
}