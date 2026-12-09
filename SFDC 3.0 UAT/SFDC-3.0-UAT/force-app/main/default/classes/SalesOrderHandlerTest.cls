@IsTest
private class SalesOrderHandlerTest {
    private static final List<String> TEXT_FIELDS = new List<String>{
        'Notify_Party__c', 'Header_Note_1__c', 'Shipping_Mark__c', 'Additional_Terms__c',
        'Shipping_Instructions__c', 'Printed_Doc_Notes_External__c', 'Marketing_Notes__c', 'Product_Proposal_Items__c'
    };

    private static String soNumber(Integer i) {
        return String.valueOf(1000000000 + i);
    }

    private static Order__c newOrder(Id accId, Id oppId, Integer i) {
        Order__c ord = new Order__c(
            Account__c = accId, Opportunity__c = oppId, SO_Reference_Id__c = soNumber(i),
            Sales_Org__c = '1100', Distribution_Channel__c = '01', Division__c = 'CP',
            LoB__c = 'Pharma (PH)', Repeat_Order__c = true
        );
        for (String f : TEXT_FIELDS) {
            ord.put(f, f + ' ' + i);
        }
        return ord;
    }

    // Mirrors the SalesOrderCreateAction query.
    private static List<Order__c> requery(Set<Id> ids) {
        return Database.query('SELECT ' + SalesOrderHandler.orderFieldsForQuery() + ' FROM Order__c WHERE Id IN :ids');
    }

    private static Map<String, SalesOrder__c> soByNumber() {
        Map<String, SalesOrder__c> res = new Map<String, SalesOrder__c>();
        for (SalesOrder__c so : Database.query(
            'SELECT SALES_ORDER__c, Order_Id__c, Quote__c, Opportunity__c, LoB__c, Repeat_Order__c, '
            + String.join(TEXT_FIELDS, ', ') + ' FROM SalesOrder__c'
        )) {
            res.put(so.SALES_ORDER__c, so);
        }
        return res;
    }

    // Same Branch account / Opportunity setup as OpportunityToOrderHandlerTest (lookup filters, required picklists).
    private static Opportunity newOpportunityWithSyncedQuote(Account acct, Quote[] quoteOut) {
        Set<String> orderSalesOrgs = new Set<String>();
        for (Schema.PicklistEntry e : Order__c.Sales_Org__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                orderSalesOrgs.add(e.getValue());
            }
        }
        String salesOrg;
        for (Schema.PicklistEntry e : Opportunity.Sales_Org__c.getDescribe().getPicklistValues()) {
            if (e.isActive() && orderSalesOrgs.contains(e.getValue())) {
                salesOrg = e.getValue();
                break;
            }
        }
        Opportunity opp = new Opportunity(
            Name = 'SO Handler Test Opp', AccountId = acct.Id, StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30), Purchase_Order_Type__c = 'Standard Order', Sales_Org__c = salesOrg
        );
        insert opp;
        Id stdPricebookId = Test.getStandardPricebookId();
        update new Pricebook2(Id = stdPricebookId, IsActive = true);
        Quote q = new Quote(Name = 'SO Handler Test Quote', OpportunityId = opp.Id, Pricebook2Id = stdPricebookId);
        insert q;
        update new Opportunity(Id = opp.Id, SyncedQuoteId = q.Id);
        quoteOut[0] = q;
        return opp;
    }

    private static Account newBranchAccount() {
        Account acct = buildBranchAccount();
        insert acct;
        return acct;
    }

    private static Account buildBranchAccount() {
        String country;
        for (Schema.PicklistEntry e : Account.Country__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                country = e.getValue();
                break;
            }
        }
        String grouping;
        for (Schema.PicklistEntry e : Account.Partner_Function_Grouping__c.getDescribe().getPicklistValues()) {
            if (e.getLabel() == 'Branch - Sold To/Bill To/Ship To') {
                grouping = e.getValue();
            }
        }
        Account acct = new Account(
            Name = 'SO Handler Test Account', Country__c = country, Partner_Function_Grouping__c = grouping,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId()
        );
        return acct;
    }

    @IsTest
    static void testAddressesFromPartySapAddress() {
        Account acct = buildBranchAccount();
        acct.Country__c = 'IN';
        acct.Region_SAP__c = 'IN_06';
        acct.City__c = 'VADODARA';
        acct.Zip_Postal_Code__c = '390011';
        acct.Address_Line_1__c = 'B-21';
        acct.Address_Line_2__c = 'AIRPORT CIRCLE';
        insert acct;
        Order__c ord = newOrder(acct.Id, null, 7);
        insert ord;
        SalesOrder__c so = new SalesOrder__c(SALES_ORDER__c = soNumber(7));

        Test.startTest();
        insert so;
        Test.stopTest();

        so = [SELECT BillingAddress__Street__s, BillingAddress__City__s, BillingAddress__PostalCode__s, BillingAddress__CountryCode__s,
                     BillingAddress__StateCode__s, ShippingAddress__Street__s, ShippingAddress__City__s, ShippingAddress__StateCode__s
              FROM SalesOrder__c WHERE Id = :so.Id];
        Assert.areEqual('AIRPORT CIRCLE\nB-21', so.BillingAddress__Street__s);
        Assert.areEqual('VADODARA', so.BillingAddress__City__s);
        Assert.areEqual('390011', so.BillingAddress__PostalCode__s);
        Assert.areEqual('IN', so.BillingAddress__CountryCode__s);
        Assert.areEqual('GJ', so.BillingAddress__StateCode__s, 'SAP region should map to the state by name');
        Assert.areEqual(so.BillingAddress__Street__s, so.ShippingAddress__Street__s, 'No Ship-to: the Order Account address is used');
        Assert.areEqual('GJ', so.ShippingAddress__StateCode__s);
    }

    @IsTest
    static void testCopiesOrderDetailsAndSyncedQuote() {
        Account acct = newBranchAccount();
        Quote[] q = new Quote[1];
        Opportunity opp = newOpportunityWithSyncedQuote(acct, q);
        Order__c ord = newOrder(acct.Id, opp.Id, 1);
        insert ord;
        List<Order__c> orders = requery(new Set<Id>{ ord.Id });

        Test.startTest();
        SalesOrderHandler.createFromOrders(orders);
        Test.stopTest();

        SalesOrder__c so = soByNumber().get(soNumber(1));
        Assert.isNotNull(so, 'Sales order should be created');
        Assert.areEqual(ord.Id, so.Order_Id__c, 'Sales order should link back to its order');
        Assert.areEqual(opp.Id, so.Opportunity__c);
        Assert.areEqual(q[0].Id, so.Quote__c, 'Quote should come from the opportunity synced quote');
        Assert.areEqual('PH', so.LoB__c, 'Order LoB label should map to the bare SalesOrder code');
        Assert.isTrue(so.Repeat_Order__c);
        for (String f : TEXT_FIELDS) {
            Assert.areEqual(orders[0].get(f), so.get(f), f + ' should copy from the order');
        }
    }

    @IsTest
    static void testSapCreatedSalesOrderFilledFromOrder() {
        Account acct = newBranchAccount();
        Order__c ord = newOrder(acct.Id, null, 1);
        insert ord;
        Product2 prod = new Product2(Name = 'SO Line Bottle', ProductCode = 'SOL-001', IsActive = true);
        insert prod;
        insert new Order_Line_Item__c(Order__c = ord.Id, Quantity__c = 1200, Material__c = prod.Id, Amount__c = 5000,
            Quality_Level__c = 'A', Storage_Location__c = 'FG01');
        // SAP sends only its own values and no Order link; the SO number finds the Order.
        SalesOrder__c so = new SalesOrder__c(SALES_ORDER__c = soNumber(1), Order_Type__c = 'ZEXO');

        Test.startTest();
        insert so;
        Test.stopTest();

        so = [SELECT Order_Id__c, Account__c, Order_Type__c, Sales_Organization__c, Distribution_Channel__c,
                     LoB__c, Repeat_Order__c, Notify_Party__c, Header_Note_1__c
              FROM SalesOrder__c WHERE Id = :so.Id];
        Assert.areEqual(ord.Id, so.Order_Id__c, 'Order should be linked by SO number');
        Assert.areEqual(acct.Id, so.Account__c);
        Assert.areEqual('ZEXO', so.Order_Type__c, 'Value sent by SAP must be kept');
        Assert.areEqual('1100', so.Sales_Organization__c);
        Assert.areEqual('01', so.Distribution_Channel__c);
        Assert.areEqual('PH', so.LoB__c);
        Assert.isTrue(so.Repeat_Order__c);
        Assert.areEqual('Notify_Party__c 1', so.Notify_Party__c);
        Assert.areEqual('Header_Note_1__c 1', so.Header_Note_1__c);
        Assert.areEqual(so.Id, [SELECT Sales_Order__c FROM Order__c WHERE Id = :ord.Id].Sales_Order__c,
            'Order should point to its Sales Order');
        List<SalesOrder_Line_Item__c> lines = [SELECT SO_Unique_Value__c, Order_Quantity__c, Material__c, Item_Description__c,
                                                      Amount__c, Quality_Level__c, Storage_Location__c
                                               FROM SalesOrder_Line_Item__c WHERE SalesOrder__c = :so.Id];
        Assert.areEqual(1, lines.size(), 'Order line item should be copied to the Sales Order');
        Assert.areEqual(soNumber(1) + '-10', lines[0].SO_Unique_Value__c);
        Assert.areEqual(1200, lines[0].Order_Quantity__c);
        Assert.areEqual('SOL-001', lines[0].Material__c);
        Assert.areEqual('SO Line Bottle', lines[0].Item_Description__c);
        Assert.areEqual(5000, lines[0].Amount__c);
        Assert.areEqual('A - Premium Cosmetic', lines[0].Quality_Level__c, 'Bare code should map to the SO line value');
        Assert.areEqual('FG01', lines[0].Storage_Location__c);
        Assert.areEqual(Date.today(), [SELECT SAP_Created_date__c FROM SalesOrder_Line_Item__c WHERE Id = :lines[0].Id].SAP_Created_date__c,
            'SAP Created date should be the Sales Order created date');
        Assert.areEqual(5000, [SELECT Total_Order_Amount__c FROM Order__c WHERE Id = :ord.Id].Total_Order_Amount__c,
            'Order total should follow the line Amount roll-up');
    }

    @IsTest
    static void testOnlyLinesSentToSapReachSalesOrder() {
        Order__c ord = newOrder(newBranchAccount().Id, null, 5);
        insert ord;
        insert new List<Order_Line_Item__c>{
            new Order_Line_Item__c(Order__c = ord.Id, Quantity__c = 10),
            new Order_Line_Item__c(Order__c = ord.Id, Quantity__c = 20, Sent_to_SAP__c = true)
        };
        SalesOrder__c so = new SalesOrder__c(SALES_ORDER__c = soNumber(5));

        Test.startTest();
        insert so;
        Test.stopTest();

        List<SalesOrder_Line_Item__c> lines = [SELECT SO_Unique_Value__c, Order_Quantity__c FROM SalesOrder_Line_Item__c WHERE SalesOrder__c = :so.Id];
        Assert.areEqual(1, lines.size(), 'The line not sent to SAP must not reach the Sales Order');
        Assert.areEqual(20, lines[0].Order_Quantity__c);
        Assert.areEqual(soNumber(5) + '-10', lines[0].SO_Unique_Value__c, 'Item number should match the one sent to SAP');
    }

    @IsTest
    static void testDispatchDeliveryDateCopiedToOnlyLine() {
        Account acct = newBranchAccount();
        Order__c ord = newOrder(acct.Id, null, 3);
        insert ord;
        insert new Order_Line_Item__c(Order__c = ord.Id, Quantity__c = 10);
        SalesOrder__c so = new SalesOrder__c(SALES_ORDER__c = soNumber(3));
        insert so;
        Date delivery = Date.today().addDays(7);

        Test.startTest();
        // SAP links the Dispatch to the Sales Order header only.
        insert new Dispatch__c(SalesOrder__c = so.Id, Invoice_No__c = 'INV-3', Delivery_Date_PGI__c = delivery);
        Test.stopTest();

        Assert.areEqual(delivery, [SELECT Delivery_Date__c FROM SalesOrder_Line_Item__c WHERE SalesOrder__c = :so.Id].Delivery_Date__c,
            'Dispatch Delivery Date should reach the Sales Order only line');
        Assert.areEqual(acct.Id, [SELECT SO_Account_Name__c FROM Dispatch__c WHERE SalesOrder__c = :so.Id].SO_Account_Name__c,
            'Dispatch account should come from its Sales Order');
    }

    @IsTest
    static void testSdCategoryFromOwnOrderTypeWithoutOrder() {
        SalesOrder__c contractSo = new SalesOrder__c(SALES_ORDER__c = soNumber(8), Order_Type__c = 'ZQC');
        SalesOrder__c orderSo = new SalesOrder__c(SALES_ORDER__c = soNumber(9), Order_Type__c = 'ZDOM');
        SalesOrder__c noTypeSo = new SalesOrder__c(SALES_ORDER__c = soNumber(10));

        Test.startTest();
        insert new List<SalesOrder__c>{ contractSo, orderSo, noTypeSo };
        Test.stopTest();

        Map<Id, SalesOrder__c> sos = new Map<Id, SalesOrder__c>([SELECT SD_Document_Category__c FROM SalesOrder__c]);
        Assert.areEqual('G', sos.get(contractSo.Id).SD_Document_Category__c);
        Assert.areEqual('C', sos.get(orderSo.Id).SD_Document_Category__c);
        Assert.isNull(sos.get(noTypeSo.Id).SD_Document_Category__c, 'No Order Type, nothing to derive');
    }

    @IsTest
    static void testBlankSapPoDateKeepsOrderDateAndReachesSalesOrder() {
        // Order PO is a Number in DEV and Text in UAT; build the test data for whichever this org has.
        Boolean poIsNumber = Schema.SObjectType.Order__c.fields.Cust_ref_PO__c.getType() == Schema.DisplayType.DOUBLE;
        List<FieldsMapping__c> maps = new List<FieldsMapping__c>();
        for (List<String> m : new List<List<String>>{
                new List<String>{'ORDER_ID', 'Id', 'Id'},
                new List<String>{'SALES_ORDER', 'SO_Reference_Id__c', 'Text'},
                new List<String>{'PO_NUMBER', 'Cust_ref_PO__c', poIsNumber ? 'Decimal' : 'Text'},
                new List<String>{'PO_DATE', 'Cust_ref_PODate__c', 'Date'}}) {
            maps.add(new FieldsMapping__c(Salesforce_Object__c = 'Order', SAP_Api_Name__c = m[0], Salesforce_API_Name__c = m[1], Data_Type__c = m[2]));
        }
        insert maps;
        Account acct = newBranchAccount();
        Opportunity opp = newOpportunityWithSyncedQuote(acct, new Quote[1]);
        Date poDate = Date.newInstance(2026, 12, 1);
        Order__c ord = newOrder(acct.Id, opp.Id, 11);
        ord.SO_Reference_Id__c = null;
        ord.put('Cust_ref_PO__c', poIsNumber ? (Object) 123454321 : (Object) '123454321');
        ord.Cust_ref_PODate__c = poDate;
        insert ord;

        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/Order';
        req.httpMethod = 'PATCH';
        req.requestBody = Blob.valueOf(JSON.serialize(new List<Object>{ new Map<String, Object>{
            'SALES_ORDER' => soNumber(11), 'PO_NUMBER' => '123454321', 'PO_DATE' => '', 'ORDER_ID' => ord.Id, 'OPP_RECORDID' => opp.Id,
            'ORDER_ITEMS' => new List<Object>{ new Map<String, Object>{
                'ORDER_ITEM' => 10, 'SALES_ORDER' => soNumber(11), 'ORDER_ID' => ord.Id, 'OPP_RECORDID' => opp.Id
            }}
        }}));
        RestContext.request = req;
        RestContext.response = new RestResponse();

        Test.startTest();
        OrderInt.updateOrder();
        Test.stopTest();

        ord = [SELECT SO_Reference_Id__c, Cust_ref_PODate__c FROM Order__c WHERE Id = :ord.Id];
        Assert.areEqual(soNumber(11), ord.SO_Reference_Id__c, 'SAP update should reach the Order');
        Assert.areEqual(poDate, ord.Cust_ref_PODate__c, 'Blank PO_DATE must not erase the Order date');
        Assert.areEqual(poDate, [SELECT Cust_ref_PODate__c FROM SalesOrder__c WHERE SALES_ORDER__c = :soNumber(11)].Cust_ref_PODate__c,
            'Sales Order should copy the Order date');
    }

    @IsTest
    static void testExistingLineFilledAndHeaderDerivedValues() {
        Account acct = newBranchAccount();
        update new Account(Id = acct.Id, BillingStreet = '1 Test Road', BillingCity = 'Vadodara');
        Order__c ord = newOrder(acct.Id, null, 4);
        ord.Order_Type__c = 'ZDOM';
        insert ord;
        Product2 prod = new Product2(Name = 'SO Line Jar', ProductCode = 'SOL-004', IsActive = true);
        insert prod;
        insert new Order_Line_Item__c(Order__c = ord.Id, Quantity__c = 50, Material__c = prod.Id, Amount__c = 700);
        // Line left by SAP or by a deleted Sales Order: same key, no Sales Order, only the quantity set.
        SalesOrder_Line_Item__c orphan = new SalesOrder_Line_Item__c(SO_Unique_Value__c = soNumber(4) + '-10', Order_Quantity__c = 99);
        insert orphan;
        SalesOrder__c so = new SalesOrder__c(SALES_ORDER__c = soNumber(4));

        Test.startTest();
        insert so;
        Test.stopTest();

        so = [SELECT SD_Document_Category__c, Sales_Document_Type__c, BillingAddress__City__s FROM SalesOrder__c WHERE Id = :so.Id];
        Assert.areEqual('C', so.SD_Document_Category__c, 'A non-contract Order Type is SD category C');
        Assert.areEqual('ZDOM', so.Sales_Document_Type__c);
        Assert.areEqual('Vadodara', so.BillingAddress__City__s, 'Billing address falls back to the Order account');
        orphan = [SELECT SalesOrder__c, Order_Quantity__c, Material__c, Amount__c, SD_Document_Category__c
                  FROM SalesOrder_Line_Item__c WHERE Id = :orphan.Id];
        Assert.areEqual(so.Id, orphan.SalesOrder__c, 'Orphan line should be re-linked, not duplicated');
        Assert.areEqual(99, orphan.Order_Quantity__c, 'Existing line values must be kept');
        Assert.areEqual('SOL-004', orphan.Material__c, 'Blank line fields should be filled');
        Assert.areEqual(700, orphan.Amount__c);
        Assert.areEqual('C', orphan.SD_Document_Category__c);
        Assert.areEqual(1, [SELECT COUNT() FROM SalesOrder_Line_Item__c WHERE SalesOrder__c = :so.Id]);
    }

    @IsTest
    static void testValueNotAllowedOnSalesOrderIsSkipped() {
        Account acct = newBranchAccount();
        Order__c ord = newOrder(acct.Id, null, 2);
        ord.Order_Type__c = 'ZJIT';
        insert ord;
        SalesOrder__c so = new SalesOrder__c(SALES_ORDER__c = soNumber(2));

        Test.startTest();
        insert so;
        Test.stopTest();

        so = [SELECT Order_Id__c, Order_Type__c, Account__c FROM SalesOrder__c WHERE Id = :so.Id];
        Assert.areEqual(ord.Id, so.Order_Id__c, 'Sales Order must still save and link');
        Assert.isNull(so.Order_Type__c, 'ZJIT is not a Sales Order Order Type, so it is skipped');
        Assert.areEqual(acct.Id, so.Account__c);
    }

    @IsTest
    static void testBulkWithoutOpportunity() {
        Integer n = 251;
        Account acct = newBranchAccount();
        List<Order__c> ords = new List<Order__c>();
        for (Integer i = 0; i < n; i++) {
            ords.add(newOrder(acct.Id, null, i));
        }
        insert ords;
        List<Order__c> orders = requery(new Map<Id, Order__c>(ords).keySet());

        Test.startTest();
        Integer before = Limits.getQueries();
        SalesOrderHandler.createFromOrders(orders);
        Integer used = Limits.getQueries() - before;
        Test.stopTest();

        Assert.isTrue(used <= 5, 'Expected a bounded number of queries, used ' + used);
        Map<String, SalesOrder__c> sos = soByNumber();
        Assert.areEqual(n, sos.size());
        for (Integer i = 0; i < n; i++) {
            SalesOrder__c so = sos.get(soNumber(i));
            Assert.isNull(so.Quote__c, 'No opportunity means no quote');
            Assert.areEqual('Notify_Party__c ' + i, so.Notify_Party__c);
        }
    }
}