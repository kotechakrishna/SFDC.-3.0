@isTest
public class OrderTransformerTest {

    @testSetup
    static void setupTestData() {
        Order__c order = new Order__c(
            Order_Type__c = 'ZDOM',
            Sales_Org__c = '1100',
            Distribution_Channel__c = '01',
            Division__c = '00',
            Cust_ref_PO__c = 'PO12345',
            Cust_ref_PODate__c = Date.today(),
            Inco_Terms__c = 'EXW',
            Inco_Location__c = 'Kolkata',
            Payment_Term__c = 'Z001',
            SO_Reference_Id__c = 'SO12345'
            //Order_Quantity__c=5000
        );
        insert order;

        Order_Line_Item__c lineItem1 = new Order_Line_Item__c(
            Order__c = order.Id,
            Plant__c = '1130',
            Customer_Delivery_Date__c = Date.today().addDays(10),
            Amount__c = 500,
            Quality_Level__c = 'A - Premium Cosmetic',
            Quantity__c = 50
        );

        Order_Line_Item__c lineItem2 = new Order_Line_Item__c(
            Order__c = order.Id,
            Plant__c = '1120',
            Customer_Delivery_Date__c = Date.today().addDays(15),
            Amount__c = 500,
            Quality_Level__c = 'B - Cosmetic',
            Quantity__c = 50
        );
        insert new List<Order_Line_Item__c>{lineItem1, lineItem2};

        ContentVersion contentVersion = new ContentVersion(
            Title = 'Attachment',
            PathOnClient = 'Attachment.pdf',
            VersionData = Blob.valueOf('Test Attachment')
        );
        insert contentVersion;

        /*ContentDocumentLink contentDocumentLink = new ContentDocumentLink(
            LinkedEntityId = order.Id,
            ContentDocumentId = contentVersion.ContentDocumentId
        );
        insert contentDocumentLink;*/
    }

    static testMethod void testTransformOrder() {
        Order__c testOrder = [SELECT Id, Order_Type__c, Sales_Org__c, Order_Amount__c,Order_Quantity__c,Cust_ref_PODate__c,Cust_ref_PO__c,Distribution_Channel__c,Division__c,Inco_Terms__c, Inco_Location__c, Payment_Term__c,SO_Reference_Id__c FROM Order__c LIMIT 1];

        Test.startTest();
        OrderWrapper orderWrapper = OrderTransformer.transformOrder(testOrder);
        Test.stopTest();

        System.assertNotEquals(null, orderWrapper);
        System.assertEquals('ZDOM', orderWrapper.Order.OrderDetails.Order_type);
        System.assertEquals('1100', orderWrapper.Order.OrderDetails.Sales_org);
        System.assertEquals('PO12345', orderWrapper.Order.OrderDetails.Cust_ref_PO);
        System.assertEquals(2, orderWrapper.Order.OrderLineItems.size());

        //System.assertNotEquals(null, orderWrapper.Order.OrderDetails.Attachment);
        //System.assertEquals('Attachment', orderWrapper.Order.OrderDetails.Attachment.File_Name);
    }

    static testMethod void testGetOrderJson() {
        Order__c testOrder = [SELECT Id, Order_Type__c, Cust_ref_PODate__c,Order_Quantity__c,Order_Amount__c,Sales_Org__c, Cust_ref_PO__c,Distribution_Channel__c,Division__c,Inco_Terms__c, Inco_Location__c, Payment_Term__c,SO_Reference_Id__c FROM Order__c LIMIT 1];

        Test.startTest();
        String jsonOutput = OrderTransformer.getOrderJson(testOrder);
        Test.stopTest();

        System.assertNotEquals(null, jsonOutput);
        System.assert(jsonOutput.contains('"Order_type":"ZDOM"'));
        System.assert(jsonOutput.contains('"Sales_org":"1100"'));
    }
}