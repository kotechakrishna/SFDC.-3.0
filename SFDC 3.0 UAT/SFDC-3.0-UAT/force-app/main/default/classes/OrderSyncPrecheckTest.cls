@IsTest
private class OrderSyncPrecheckTest {

    @IsTest
    static void failsWhenPartiesAndQuoteMissing() {
        Account acc = TestDataFactory.createAccountAndOpportunity();
        Opportunity opp = [SELECT Id FROM Opportunity WHERE AccountId = :acc.Id LIMIT 1];
        Order__c ord = new Order__c(Account__c = acc.Id, Opportunity__c = opp.Id);
        insert ord;

        OrderSyncPrecheck.Result r = OrderSyncPrecheck.check(ord.Id);
        Assert.isFalse(r.ok);
        Assert.areEqual(3, r.orderParties.size());
        Assert.isFalse(r.orderParties[0].valid);
    }

    @IsTest
    static void passesWhenPartiesMatchAndActive() {
        Account acc = TestDataFactory.createAccountAndOpportunity();
        acc.AccountNumber = '1000001';
        acc.Accout_Status__c = 'Active';
        update acc;
        Opportunity opp = [SELECT Id FROM Opportunity WHERE AccountId = :acc.Id LIMIT 1];
        Quote q = [SELECT Id FROM Quote WHERE OpportunityId = :opp.Id LIMIT 1];
        q.Bill_To_Party__c = acc.Id;
        q.Ship_To_Party__c = acc.Id;
        update q;
        update new Opportunity(Id = opp.Id, SyncedQuoteId = q.Id, Sold_to_Party__c = acc.Id);
        Order__c ord = new Order__c(Account__c = acc.Id, Opportunity__c = opp.Id,
            Sold_to_Party__c = acc.Id, Bill_to_Party__c = acc.Id, Ship_to_Party__c = acc.Id);
        insert ord;

        Test.startTest();
        OrderSyncPrecheck.Result r = OrderSyncPrecheck.check(ord.Id);
        Test.stopTest();
        Assert.isTrue(r.ok, String.valueOf(r.errors));
    }

    private class SapMock implements HttpCalloutMock {
        private String message;
        SapMock(String message) {
            this.message = message;
        }
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"access_token":"t","E_RETURN":{"MESSAGE":"' + message + '"}}');
            return res;
        }
    }

    // Order with lines of quantity 10, 20, 30 and amount 100, 200, 300
    private static List<Order_Line_Item__c> newOrderLines() {
        Order__c ord = new Order__c(Sales_Org__c = '1100');
        insert ord;
        List<Order_Line_Item__c> lines = new List<Order_Line_Item__c>();
        for (Integer i = 1; i <= 3; i++) {
            lines.add(new Order_Line_Item__c(Order__c = ord.Id, Quantity__c = i * 10, Amount__c = i * 100));
        }
        insert lines;
        return lines;
    }

    private static Set<Id> sentIds() {
        return new Map<Id, Order_Line_Item__c>([
            SELECT Id FROM Order_Line_Item__c WHERE Sent_to_SAP__c = true WITH SYSTEM_MODE
        ]).keySet();
    }

    @IsTest
    static void sendsAllLinesAndMarksThem() {
        List<Order_Line_Item__c> lines = newOrderLines();
        Test.setMock(HttpCalloutMock.class, new SapMock(IntegrationSetup.ORDER_SUCCESS_RESPONSE));

        Test.startTest();
        SAPResponseWrapper res = SAPIntegration.postOrderToSAP(lines[0].Order__c);
        Test.stopTest();

        Assert.areEqual(200, res.statusCode, res.responseBody);
        OrderWrapper sent = (OrderWrapper) JSON.deserialize(res.payload, OrderWrapper.class);
        Assert.areEqual(3, sent.Order.OrderLineItems.size());
        Assert.areEqual(new Map<Id, Order_Line_Item__c>(lines).keySet(), sentIds());
    }

    @IsTest
    static void sapErrorMarksNothing() {
        List<Order_Line_Item__c> lines = newOrderLines();
        Test.setMock(HttpCalloutMock.class, new SapMock('Some SAP error'));
        Test.startTest();
        SAPIntegration.postOrderToSAP(lines[0].Order__c);
        Test.stopTest();
        Assert.isTrue(sentIds().isEmpty());
    }
}