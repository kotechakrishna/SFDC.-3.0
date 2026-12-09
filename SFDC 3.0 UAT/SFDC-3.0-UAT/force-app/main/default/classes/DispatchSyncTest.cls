@IsTest
private class DispatchSyncTest {

    private static final String SO_NO = '0010005776';
    private static final String DELIVERY = '8000004274';

    @TestSetup
    static void setup() {
        List<FieldsMapping__c> maps = new List<FieldsMapping__c>();
        for (List<String> m : new List<List<String>>{
                new List<String>{'DELIVERY', 'DELIVERY__c', 'Text'},
                new List<String>{'DEL_ITEM', 'DEL_ITEM__c', 'Integer'},
                new List<String>{'DEL_STATUS', 'Delivery_Status__c', 'Text'},
                new List<String>{'DEL_ITEM_QTY', 'DEL_ITEM_QTY__c', 'Decimal'},
                new List<String>{'PGI_DATE', 'Delivery_Date_PGI__c', 'Date'},
                new List<String>{'INVOICE_STATUS', 'Invoice_Status__c', 'Text'},
                new List<String>{'INVOICE_AMOUNT', 'INVOICE_AMOUNT__c', 'Decimal'}}) {
            maps.add(new FieldsMapping__c(Salesforce_Object__c = 'Dispatch', SAP_Api_Name__c = m[0], Salesforce_API_Name__c = m[1], Data_Type__c = m[2]));
        }
        insert maps;
    }

    // Same shape SAP sends: delivery created (status A, no PGI date) or PGI (status B with PGI date).
    private static String body(String soNo, Integer lines, Boolean pgi) {
        List<Object> dels = new List<Object>();
        for (Integer i = 1; i <= lines; i++) {
            dels.add(new Map<String, Object>{
                'DELIVERY' => DELIVERY, 'DEL_STATUS' => pgi ? 'B' : 'A', 'DEL_ITEM' => i * 10, 'DEL_ITEM_STATUS' => 'C',
                'DEL_ITEM_QTY' => 1222.0, 'UOM' => 'EA', 'PGI_DATE' => pgi ? '2026-11-27' : '', 'INVOICE' => '',
                'INVOICE_DATE' => '', 'INVOICE_STATUS' => 'Not Generated', 'INVOICE_AMOUNT' => 0, 'INVOICE_CURR' => ''
            });
        }
        return JSON.serialize(new List<Object>{ new Map<String, Object>{
            'SALES_ORDER' => soNo, 'ORDER_TYPE' => 'ZDOM', 'ORDER_STATUS' => 'C', 'ORDER_ID' => '', 'OPP_RECORDID' => '',
            'ORDER_ITEMS' => new List<Object>{ new Map<String, Object>{
                'ORDER_ITEM' => 10, 'MATERIAL_DES' => 'F3QQ822008300001', 'ITEM_QTY' => 1222.0, 'UOM' => 'EA',
                'SALES_ORDER' => soNo, 'CUSTOMER_CODE' => '0006001093', 'PLANT' => '1130', 'DEL_ITEMS' => dels
            }}
        }});
    }

    @IsTest
    static void deliveryCreatesDispatchAndPgiUpdatesSameRecord() {
        SalesOrder__c so = new SalesOrder__c(SALES_ORDER__c = SO_NO);
        insert so;

        Test.startTest();
        List<Database.UpsertResult> created = DispatchSync.upsertFromOrders(body(SO_NO, 1, false));
        List<Database.UpsertResult> updated = DispatchSync.upsertFromOrders(body(SO_NO, 1, true));
        Test.stopTest();

        Assert.isTrue(created[0].isSuccess() && created[0].isCreated(), 'Delivery message should create the Dispatch');
        Assert.isTrue(updated[0].isSuccess() && !updated[0].isCreated(), 'PGI message should update, not create');
        Dispatch__c d = [SELECT Name, DispatchUniqId__c, SalesOrder__c, Delivery_Status__c, Delivery_Date_PGI__c, DEL_ITEM_QTY__c, INVOICE_AMOUNT__c FROM Dispatch__c];
        Assert.areEqual(DELIVERY, d.Name, 'Name is the delivery number');
        Assert.areEqual(DELIVERY + '10', d.DispatchUniqId__c, 'Key is delivery + item');
        Assert.areEqual(so.Id, d.SalesOrder__c, 'Linked to the Sales Order by SO number');
        Assert.areEqual('B', d.Delivery_Status__c, 'PGI status applied');
        Assert.areEqual(Date.newInstance(2026, 11, 27), d.Delivery_Date_PGI__c, 'PGI date applied');
        Assert.areEqual(1222, d.DEL_ITEM_QTY__c, 'Quantity mapped');
        Assert.isNull(d.INVOICE_AMOUNT__c, 'Zero amounts are not written');
    }

    @IsTest
    static void dispatchSavedEvenWithoutSalesOrder() {
        List<Database.UpsertResult> res = DispatchSync.upsertFromOrders(body('9999999999', 1, false));
        Assert.isTrue(res[0].isSuccess(), 'Dispatch should still save');
        Assert.isNull([SELECT SalesOrder__c FROM Dispatch__c].SalesOrder__c, 'No Sales Order to link yet');
    }

    @IsTest
    static void bulkDeliveryLines() {
        insert new SalesOrder__c(SALES_ORDER__c = SO_NO);
        Test.startTest();
        List<Database.UpsertResult> res = DispatchSync.upsertFromOrders(body(SO_NO, 251, false));
        Test.stopTest();
        Assert.areEqual(251, res.size(), 'One result per delivery line');
        Assert.areEqual(251, [SELECT COUNT() FROM Dispatch__c WHERE Name = :DELIVERY], 'One Dispatch per delivery line');
    }

    @IsTest
    static void noDeliveryLinesDoesNothing() {
        String noDel = body(SO_NO, 0, false);
        Assert.isTrue(DispatchSync.upsertFromOrders(noDel).isEmpty(), 'No DEL_ITEMS, no DML');
        Assert.areEqual(0, [SELECT COUNT() FROM Dispatch__c], 'Nothing created');
    }

    @IsTest
    static void orderPatchEndpointCreatesDispatch() {
        insert new SalesOrder__c(SALES_ORDER__c = SO_NO);
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/Order';
        req.httpMethod = 'PATCH';
        req.requestBody = Blob.valueOf(body(SO_NO, 1, false));
        RestContext.request = req;
        RestContext.response = new RestResponse();

        Test.startTest();
        OrderInt.updateOrder();
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Dispatch__c WHERE Name = :DELIVERY AND SalesOrder__r.SALES_ORDER__c = :SO_NO],
            'PATCH /Order should create the Dispatch from DEL_ITEMS');
    }

    @IsTest
    static void lifeCycleEndpointNamesDispatch() {
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/OrderLifeCycle';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(body(SO_NO, 1, true));
        RestContext.request = req;
        RestContext.response = new RestResponse();

        Test.startTest();
        OrderLifeCycleIntegration.processOrder();
        Test.stopTest();

        Dispatch__c d = [SELECT Name, Delivery_Status__c, Delivery_Date_PGI__c, SalesOrder__c FROM Dispatch__c];
        Assert.areEqual(DELIVERY, d.Name, 'Name is the delivery number');
        Assert.areEqual('B', d.Delivery_Status__c, 'Status mapped');
        Assert.isNotNull(d.SalesOrder__c, 'Linked to the upserted Sales Order');
    }
}