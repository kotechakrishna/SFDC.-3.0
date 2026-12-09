/**
 * SampleRequestController_Tests
 * Test class for SampleRequestController.
 * Covers parent context resolution, product lookup, address auto-population,
 * picklist value retrieval, and sample request submission for the Request
 * Sample LWC component used on Account and Opportunity pages.
 */
@IsTest
private class SampleRequestController_Tests {

    static User testUser;
    static Account testAccount;
    static Contact testContact;
    static Opportunity testOpportunity;
    static Product2 testProduct;

    // Creates test data for all test methods. Uses static variables with null guard.
    private static void createTestData() {
        if (testUser != null) {
            return;
        }

        // Create test user with Standard User profile
        Profile stdProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        testUser = new User(
            FirstName = 'Sample',
            LastName = 'TestUser',
            Email = 'sample.testuser@pgpglass.test',
            Username = 'sample.testuser@pgpglass.test.' + System.currentTimeMillis(),
            Alias = 'smplts',
            TimeZoneSidKey = 'America/New_York',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            ProfileId = stdProfile.Id,
            LanguageLocaleKey = 'en_US'
        );
        insert testUser;
        Assert.isNotNull(testUser.Id, 'Test user should be created');

        // Create parent entity account first (required by Opportunity lookup filter)
        Map<String, Schema.RecordTypeInfo> rtMap = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName();
        Id entityRtId = rtMap.get('Parent_Entity').getRecordTypeId();
        Id branchRtId = rtMap.get('Branch').getRecordTypeId();

        Account parentEntity = new Account(
            Name = 'Test Parent Entity',
            RecordTypeId = entityRtId,
            Country__c = 'IN',
            Region__c = 'Goa'
        );
        insert parentEntity;

        // Create branch account as child with billing and shipping addresses
        testAccount = new Account(
            Name = 'Test Sample Account',
            RecordTypeId = branchRtId,
            ParentId = parentEntity.Id,
            Country__c = 'IN',
            Region__c = 'Goa',
            Sold_To__c = 'Yes',
            Partner_Function_Grouping__c = 'BP01',
            BillingStreet = '100 Corporate Blvd',
            BillingCity = 'Mumbai',
            BillingStateCode = 'MH',
            BillingPostalCode = '400001',
            BillingCountryCode = 'IN',
            ShippingStreet = '200 Warehouse Rd',
            ShippingCity = 'Pune',
            ShippingStateCode = 'MH',
            ShippingPostalCode = '411001',
            ShippingCountryCode = 'IN'
        );
        insert testAccount;
        Assert.isNotNull(testAccount.Id, 'Test account should be created');

        // Create test contact with mailing address
        testContact = new Contact(
            FirstName = 'Sample',
            LastName = 'Contact',
            AccountId = testAccount.Id,
            MailingStreet = '300 Contact Lane',
            MailingCity = 'Delhi',
            MailingStateCode = 'DL',
            MailingPostalCode = '110001',
            MailingCountryCode = 'IN',
            Other_Address_Line_1__c = '300 Contact Lane',
            Other_City__c = 'Delhi',
            Other_Zip_Postal_Code__c = '110001'
        );
        insert testContact;
        Assert.isNotNull(testContact.Id, 'Test contact should be created');

        // Create test opportunity with required Status__c and Lob__c fields
        testOpportunity = new Opportunity(
            Name = 'Test Sample Opportunity',
            AccountId = testAccount.Id,
            StageName = 'Prospect',
            CloseDate = Date.today().addDays(30),
            Status__c = 'Gathering Inputs',
            Lob__c = 'Cosmetic & Perfume (CP)'
        );
        insert testOpportunity;
        Assert.isNotNull(testOpportunity.Id, 'Test opportunity should be created');

        // Activate standard pricebook (required by Product2Trigger -> CreateCurrenyPriceBookEntries)
        Pricebook2 stdPb = new Pricebook2(
            Id = Test.getStandardPricebookId(),
            IsActive = true
        );
        update stdPb;

        // Create test product with ProductCode as material number
        testProduct = new Product2(
            Name = 'Test Glass Product',
            ProductCode = 'MAT-001',
            IsActive = true
        );
        insert testProduct;
        Assert.isNotNull(testProduct.Id, 'Test product should be created');
    }

    // Tests getParentContext returns Account and Opportunity context from Opportunity
    @IsTest
    static void testGetParentContextFromOpportunity() {
        createTestData();

        Test.startTest();
        Map<String, String> context = SampleRequestController.getParentContext(testOpportunity.Id, 'Opportunity');
        Assert.isNotNull(context.get('accountId'), 'Account ID should be returned');
        Assert.isNotNull(context.get('opportunityName'), 'Opportunity name should be returned');
        Assert.areEqual('Test Sample Opportunity', context.get('opportunityName'), 'Opportunity name should match');
        Test.stopTest();
    }

    // Tests getParentContext returns Account context from Account
    @IsTest
    static void testGetParentContextFromAccount() {
        createTestData();

        Test.startTest();
        Map<String, String> context = SampleRequestController.getParentContext(testAccount.Id, 'Account');
        Assert.areEqual(testAccount.Id, (Id) context.get('accountId'), 'Account ID should match');
        Assert.areEqual('Test Sample Account', context.get('accountName'), 'Account name should match');
        Test.stopTest();
    }

    // Tests getPicklistValues returns picklist values for all fields
    @IsTest
    static void testGetPicklistValues() {
        Test.startTest();
        Map<String, List<Map<String, String>>> result = SampleRequestController.getPicklistValues();
        Assert.isNotNull(result.get('plantValues'), 'Plant values should be returned');
        Assert.isNotNull(result.get('courierValues'), 'Courier values should be returned');
        Assert.isNotNull(result.get('sampleQualityValues'), 'Sample quality values should be returned');
        Assert.isNotNull(result.get('statusValues'), 'Status values should be returned');
        Assert.isFalse(result.get('statusValues').isEmpty(), 'Status values should not be empty');
        Test.stopTest();
    }

    // Tests getProducts returns active products matching search term
    @IsTest
    static void testGetProducts() {
        createTestData();

        Test.startTest();
        System.runAs(testUser) {
            List<Map<String, String>> results = SampleRequestController.getProducts('Test Glass');
            Assert.isFalse(results.isEmpty(), 'Should return at least one product');
            Assert.areEqual('Test Glass Product', results[0].get('name'), 'Product name should match');
            Assert.areEqual('MAT-001', results[0].get('productCode'), 'Product code should match');

            // Test with empty search returns products
            List<Map<String, String>> allResults = SampleRequestController.getProducts('');
            Assert.isFalse(allResults.isEmpty(), 'Empty search should return products');

            // Test with null search
            List<Map<String, String>> nullResults = SampleRequestController.getProducts(null);
            Assert.isFalse(nullResults.isEmpty(), 'Null search should return products');
        }
        Test.stopTest();
    }

    // Tests getMaterialNumber returns correct ProductCode for a product
    @IsTest
    static void testGetMaterialNumber() {
        createTestData();

        Test.startTest();
        System.runAs(testUser) {
            String materialNumber = SampleRequestController.getMaterialNumber(testProduct.Id);
            Assert.areEqual('MAT-001', materialNumber, 'Material number should match ProductCode');
        }
        Test.stopTest();
    }

    // Tests getOpportunityProducts returns product details for all active line items on the given Opportunity
    @IsTest
    static void testGetOpportunityProducts() {
        createTestData();

        // Create a second active product and add both as OpportunityLineItems on testOpportunity
        Product2 secondProduct = new Product2(
            Name = 'Second Glass Product',
            ProductCode = 'MAT-002',
            IsActive = true
        );
        insert secondProduct;

        Id stdPbId = Test.getStandardPricebookId();
        // Product automation may already create standard price book entries: reuse them, add only missing ones.
        // Multi-currency org: entries must match the Opportunity's currency.
        Id oppId = testOpportunity.Id;
        String oppCurrency = (String) Database.query(
            'SELECT CurrencyIsoCode FROM Opportunity WHERE Id = :oppId'
        )[0].get('CurrencyIsoCode');
        List<Id> productIds = new List<Id>{ testProduct.Id, secondProduct.Id };
        Map<Id, PricebookEntry> pbeByProduct = new Map<Id, PricebookEntry>();
        for (PricebookEntry existing : (List<PricebookEntry>) Database.query(
            'SELECT Id, Product2Id FROM PricebookEntry WHERE Pricebook2Id = :stdPbId'
            + ' AND Product2Id IN :productIds AND CurrencyIsoCode = :oppCurrency'
        )) {
            pbeByProduct.put(existing.Product2Id, existing);
        }
        List<PricebookEntry> missing = new List<PricebookEntry>();
        for (Product2 p : new List<Product2>{ testProduct, secondProduct }) {
            if (!pbeByProduct.containsKey(p.Id)) {
                PricebookEntry pbe = new PricebookEntry(
                    Pricebook2Id = stdPbId, Product2Id = p.Id, UnitPrice = 100, IsActive = true
                );
                pbe.put('CurrencyIsoCode', oppCurrency);
                missing.add(pbe);
                pbeByProduct.put(p.Id, pbe);
            }
        }
        insert missing;
        PricebookEntry pbe1 = pbeByProduct.get(testProduct.Id);
        PricebookEntry pbe2 = pbeByProduct.get(secondProduct.Id);

        // Set the Opportunity's pricebook so line items can attach
        testOpportunity.Pricebook2Id = stdPbId;
        // Opportunity sharing is Private: the test user must own it to read its line items.
        testOpportunity.OwnerId = testUser.Id;
        update testOpportunity;

        OpportunityLineItem oli1 = new OpportunityLineItem(
            OpportunityId = testOpportunity.Id,
            PricebookEntryId = pbe1.Id,
            Quantity = 1,
            UnitPrice = 100
        );
        OpportunityLineItem oli2 = new OpportunityLineItem(
            OpportunityId = testOpportunity.Id,
            PricebookEntryId = pbe2.Id,
            Quantity = 2,
            UnitPrice = 200
        );
        insert new List<OpportunityLineItem>{ oli1, oli2 };

        // Also create a second Opportunity with no line items to cover the empty case
        Opportunity oppNoLines = new Opportunity(
            Name = 'Opp Without Lines',
            AccountId = testAccount.Id,
            StageName = 'Prospect',
            CloseDate = Date.today().addDays(30),
            Status__c = 'Gathering Inputs',
            Lob__c = 'Cosmetic & Perfume (CP)'
        );
        insert oppNoLines;

        Test.startTest();
        System.runAs(testUser) {
            List<Map<String, String>> withLines = SampleRequestController.getOpportunityProducts(testOpportunity.Id);
            Assert.areEqual(2, withLines.size(), 'Should return both line-item products');
            Set<String> returnedIds = new Set<String>();
            Set<String> returnedNames = new Set<String>();
            for (Map<String, String> entry : withLines) {
                returnedIds.add(entry.get('id'));
                returnedNames.add(entry.get('name'));
            }
            Assert.isTrue(returnedIds.contains((String) testProduct.Id), 'First product id should be in result');
            Assert.isTrue(returnedIds.contains((String) secondProduct.Id), 'Second product id should be in result');
            Assert.isTrue(returnedNames.contains('Test Glass Product'), 'First product name should be in result');
            Assert.isTrue(returnedNames.contains('Second Glass Product'), 'Second product name should be in result');

            List<Map<String, String>> empty = SampleRequestController.getOpportunityProducts(oppNoLines.Id);
            Assert.areEqual(0, empty.size(), 'Opportunity with no line items should return empty list');

            List<Map<String, String>> nullOpp = SampleRequestController.getOpportunityProducts(null);
            Assert.areEqual(0, nullOpp.size(), 'Null opportunityId should return empty list');
        }
        Test.stopTest();
    }

    // Tests getContactAddress returns correct mailing address fields
    @IsTest
    static void testGetContactAddress() {
        createTestData();

        // Contact sharing is Private: the test user must own the contact to read it.
        testContact.OwnerId = testUser.Id;
        update testContact;

        Test.startTest();
        System.runAs(testUser) {
            Map<String, String> address = SampleRequestController.getContactAddress(testContact.Id);
            Assert.areEqual('300 Contact Lane', address.get('street'), 'Street should match contact mailing street');
            Assert.areEqual('Delhi', address.get('city'), 'City should match contact mailing city');
            Assert.areEqual('110001', address.get('postalCode'), 'Postal code should match');
        }
        Test.stopTest();
    }

    // Tests getAccountAddress returns correct billing address fields (Corporate)
    @IsTest
    static void testGetAccountAddress() {
        createTestData();

        Test.startTest();
        System.runAs(testUser) {
            Map<String, String> address = SampleRequestController.getAccountAddress(testAccount.Id);
            Assert.areEqual('100 Corporate Blvd', address.get('street'), 'Street should match account billing street');
            Assert.areEqual('Mumbai', address.get('city'), 'City should match account billing city');
            Assert.areEqual('400001', address.get('postalCode'), 'Postal code should match');
        }
        Test.stopTest();
    }

    // Tests getShipToAddress returns correct shipping address fields
    @IsTest
    static void testGetShipToAddress() {
        createTestData();
        testAccount.House_Number__c = '200';
        testAccount.Street__c = 'Retired Street';
        testAccount.Address_Line_1__c = 'Warehouse Road';
        testAccount.Address_Line_2__c = 'MIDC';
        testAccount.Address_Line_3__c = 'Gate 4';
        testAccount.City__c = 'Pune';
        testAccount.Zip_Postal_Code__c = '411001';
        update testAccount;

        Test.startTest();
        System.runAs(testUser) {
            Map<String, String> address = SampleRequestController.getShipToAddress(testAccount.Id);
            Assert.areEqual('200 Warehouse Road', address.get('street'), 'Street should be house number + Address_Line_1 (SAP Street)');
            Assert.areEqual('MIDC', address.get('street2'), 'Street 2 should be Address_Line_2');
            Assert.areEqual('Gate 4', address.get('street3'), 'Street 3 should be Address_Line_3');
            Assert.areEqual('', address.get('supplementary'), 'Supplementary stays blank');
            Assert.areEqual('Pune', address.get('city'), 'City should match account city');
            Assert.areEqual('411001', address.get('postalCode'), 'Postal code should match');
        }
        Test.stopTest();
    }

    // Tests getAccountIdFromOpportunity returns the correct Account Id
    @IsTest
    static void testGetAccountIdFromOpportunity() {
        createTestData();

        // Re-query opportunity to get the actual AccountId after triggers may reparent it
        Opportunity opp = [SELECT AccountId FROM Opportunity WHERE Id = :testOpportunity.Id LIMIT 1];

        Test.startTest();
        Id accountId = SampleRequestController.getAccountIdFromOpportunity(testOpportunity.Id);
        Assert.areEqual(opp.AccountId, accountId, 'Account Id should match the opportunity account');
        Test.stopTest();
    }

    // Tests getSampleManager returns the correct manager name and email from User_Matrix__c
    @IsTest
    static void testGetSampleManager() {
        createTestData();

        // Create a User_Matrix__c record for the plant with the sample manager user
        User_Matrix__c mapping = new User_Matrix__c(
            Manufacturing_Plant__c = '9110',
            Sample_Manager__c = testUser.Id,
            Approval_Level__c = 'Single level',
            Country__c = 'IN'
        );
        insert mapping;

        Test.startTest();
        String managerInfo = SampleRequestController.getSampleManager('9110');
        Assert.isTrue(managerInfo.contains(testUser.Email), 'Should contain manager user email');
        Assert.isTrue(managerInfo.contains('Sample TestUser'), 'Should contain manager name');

        String noManager = SampleRequestController.getSampleManager('9999');
        Assert.areEqual('', noManager, 'Should return empty for unmapped plant');

        String blankManager = SampleRequestController.getSampleManager('');
        Assert.areEqual('', blankManager, 'Should return empty for blank plant');
        Test.stopTest();
    }

    // Tests searchContacts returns direct contacts for an account
    @IsTest
    static void testSearchContactsDirect() {
        createTestData();

        Test.startTest();
        List<Map<String, String>> results = SampleRequestController.searchContacts('Sample', testAccount.Id);
        Assert.isFalse(results.isEmpty(), 'Should return direct contact');
        Assert.areEqual('Direct', results[0].get('relation'), 'Relation should be Direct');
        Assert.areEqual(testContact.Id, (Id) results[0].get('id'), 'Contact Id should match');
        Test.stopTest();
    }

    // Tests searchContacts returns related contacts via AccountContactRelation
    @IsTest
    static void testSearchContactsRelated() {
        createTestData();

        // Create a second account and contact, then relate the contact to testAccount via AccountContactRelation
        Map<String, Schema.RecordTypeInfo> rtMap = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName();
        Id entityRtId = rtMap.get('Parent_Entity').getRecordTypeId();

        Account secondAccount = new Account(
            Name = 'Second Account',
            RecordTypeId = entityRtId,
            Country__c = 'IN',
            Region__c = 'Goa'
        );
        insert secondAccount;

        Contact relatedContact = new Contact(
            FirstName = 'Related',
            LastName = 'Person',
            AccountId = secondAccount.Id,
            Email = 'related@test.com'
        );
        insert relatedContact;

        // Create AccountContactRelation to link relatedContact to testAccount
        AccountContactRelation acr = new AccountContactRelation(
            AccountId = testAccount.Id,
            ContactId = relatedContact.Id
        );
        insert acr;

        Test.startTest();
        List<Map<String, String>> results = SampleRequestController.searchContacts('Related', testAccount.Id);
        Assert.isFalse(results.isEmpty(), 'Should return related contact');
        Boolean foundRelated = false;
        for (Map<String, String> r : results) {
            if (r.get('id') == relatedContact.Id) {
                Assert.areEqual('Related', r.get('relation'), 'Relation should be Related');
                foundRelated = true;
            }
        }
        Assert.isTrue(foundRelated, 'Related contact should be found via AccountContactRelation');
        Test.stopTest();
    }

    // Tests searchContacts with no accountId returns all matching contacts
    @IsTest
    static void testSearchContactsNoAccount() {
        createTestData();

        Test.startTest();
        List<Map<String, String>> results = SampleRequestController.searchContacts('Sample', null);
        Assert.isFalse(results.isEmpty(), 'Should return contacts without account filter');
        Test.stopTest();
    }

    // Tests submitSampleRequest creates a Sample_Request__c record with correct values
    @IsTest
    static void testSubmitSampleRequest() {
        createTestData();

        Test.startTest();
        Map<String, Object> requestData = new Map<String, Object>();
        requestData.put('accountId', testAccount.Id);
        requestData.put('opportunityId', testOpportunity.Id);
        requestData.put('contactId', testContact.Id);
        requestData.put('productId', testProduct.Id);
        requestData.put('materialNumber', 'MAT-001');
        requestData.put('quantity', 10);
        requestData.put('addressType', 'Corporate Address');
        requestData.put('streetHouseNumber', '100 Corporate Blvd');
        requestData.put('street2', 'Floor 2');
        requestData.put('street3', '');
        requestData.put('supplementaryAddress', 'Near Station');
        requestData.put('postalCode', '400001');
        requestData.put('city', 'Mumbai');
        requestData.put('country', 'India');
        requestData.put('region', 'Maharashtra');
        requestData.put('sampleQuality', 'Premium');
        requestData.put('plant', '1110');
        requestData.put('courierServiceProvider', 'BlueDart');
        requestData.put('trackingNumber', 'TRK-12345');
        requestData.put('remarks', 'Test remarks for sample request');
        requestData.put('additionalEmail', 'cc1@test.com, cc2@test.com');
        requestData.put('sampleManager', 'John Doe (manager@pgpglass.test)');

        Id sampleRequestId = SampleRequestController.submitSampleRequest(requestData);
        Assert.isNotNull(sampleRequestId, 'Sample request should be created');

        // Verify the created record
        Sample_Request__c created = [
            SELECT Account__c, Opportunity__c, Product__c, Material_Number__c,
                   Quantity__c, Status__c, Address_Type__c, City__c, Sample_Quality__c,
                   Tracking_Number__c, Remarks__c, Requested_By__c,
                   Additional_Email__c, Sample_Manager__c
            FROM Sample_Request__c
            WHERE Id = :sampleRequestId
            LIMIT 1
        ];
        Assert.areEqual(testAccount.Id, created.Account__c, 'Account should match');
        Assert.areEqual(testOpportunity.Id, created.Opportunity__c, 'Opportunity should match');
        Assert.areEqual(testProduct.Id, created.Product__c, 'Product should match');
        Assert.areEqual('MAT-001', created.Material_Number__c, 'Material number should match');
        Assert.areEqual(10, created.Quantity__c, 'Quantity should be 10');
        Assert.areEqual('Draft', created.Status__c, 'Status should be Draft on save');
        Assert.areEqual('Corporate Address', created.Address_Type__c, 'Address type should match');
        Assert.areEqual('Mumbai', created.City__c, 'City should match');
        Assert.areEqual('Premium', created.Sample_Quality__c, 'Sample quality should match');
        Assert.areEqual('TRK-12345', created.Tracking_Number__c, 'Tracking number should match');
        Assert.areEqual('Test remarks for sample request', created.Remarks__c, 'Remarks should match');
        Assert.areEqual(UserInfo.getUserId(), created.Requested_By__c, 'Requested By should be current user');
        Assert.areEqual('cc1@test.com, cc2@test.com', created.Additional_Email__c, 'Additional email should match');
        Assert.areEqual('John Doe (manager@pgpglass.test)', created.Sample_Manager__c, 'Sample manager should match');
        Test.stopTest();
    }

    // Tests submitSampleRequest with Requested status and explicit requestedById
    @IsTest
    static void testSubmitSampleRequestAsRequested() {
        createTestData();

        Test.startTest();
        Map<String, Object> requestData = new Map<String, Object>();
        requestData.put('accountId', testAccount.Id);
        requestData.put('productId', testProduct.Id);
        requestData.put('materialNumber', 'MAT-001');
        requestData.put('quantity', 3);
        requestData.put('addressType', 'Corporate Address');
        requestData.put('streetHouseNumber', '100 Corporate Blvd');
        requestData.put('postalCode', '400001');
        requestData.put('city', 'Mumbai');
        requestData.put('country', 'India');
        requestData.put('region', 'Maharashtra');
        requestData.put('status', 'Requested');
        requestData.put('requestedById', testUser.Id);

        Id sampleRequestId = SampleRequestController.submitSampleRequest(requestData);
        Assert.isNotNull(sampleRequestId, 'Sample request should be created');

        Sample_Request__c created = [
            SELECT Status__c, Requested_By__c
            FROM Sample_Request__c
            WHERE Id = :sampleRequestId
            LIMIT 1
        ];
        Assert.areEqual('Requested', created.Status__c, 'Status should be Requested');
        Assert.areEqual(testUser.Id, created.Requested_By__c, 'Requested By should be the specified user');
        Test.stopTest();
    }

    // Tests submitSampleRequest from Account context without Opportunity
    @IsTest
    static void testSubmitSampleRequestFromAccount() {
        createTestData();

        Test.startTest();
        System.runAs(testUser) {
            Map<String, Object> requestData = new Map<String, Object>();
            requestData.put('accountId', testAccount.Id);
            requestData.put('productId', testProduct.Id);
            requestData.put('materialNumber', 'MAT-001');
            requestData.put('quantity', 5);
            requestData.put('addressType', 'Other Address');
            requestData.put('streetHouseNumber', '500 Custom St');
            requestData.put('postalCode', '560001');
            requestData.put('city', 'Bangalore');
            requestData.put('country', 'India');
            requestData.put('region', 'Karnataka');

            Id sampleRequestId = SampleRequestController.submitSampleRequest(requestData);
            Assert.isNotNull(sampleRequestId, 'Sample request should be created from Account');

            // Verify no opportunity is set
            Sample_Request__c created = [
                SELECT Opportunity__c, Account__c, Quantity__c
                FROM Sample_Request__c
                WHERE Id = :sampleRequestId
                LIMIT 1
            ];
            Assert.isNull(created.Opportunity__c, 'Opportunity should be null for Account-only request');
            Assert.areEqual(testAccount.Id, created.Account__c, 'Account should be set');
            Assert.areEqual(5, created.Quantity__c, 'Quantity should be 5');
        }
        Test.stopTest();
    }

    // Tests findRequestByName returns the matching record for a valid auto-number Name
    @IsTest
    static void testFindRequestByName_returnsRecord() {
        createTestData();

        Sample_Request__c sr = new Sample_Request__c(
            Account__c = testAccount.Id,
            Product__c = testProduct.Id,
            Quantity__c = 1,
            Status__c = 'Draft',
            Address_Type__c = 'Corporate Address',
            Street_House_Number__c = '100 Corporate Blvd',
            City__c = 'Mumbai',
            Postal_Code__c = '400001'
        );
        insert sr;

        Sample_Request__c inserted = [SELECT Id, Name FROM Sample_Request__c WHERE Id = :sr.Id LIMIT 1];

        Test.startTest();
        Sample_Request__c found = SampleRequestController.findRequestByName(inserted.Name);
        Test.stopTest();

        Assert.isNotNull(found, 'Should return a record for a valid Name');
        Assert.areEqual(inserted.Id, found.Id, 'Returned Id should match inserted record');
        Assert.isNotNull(found.Name, 'Name should not be null');
    }

    // Tests findRequestByName returns null for blank/null input
    @IsTest
    static void testFindRequestByName_blankReturnsNull() {
        Test.startTest();
        Assert.isNull(SampleRequestController.findRequestByName(''), 'Empty string should return null');
        Assert.isNull(SampleRequestController.findRequestByName(null), 'Null should return null');
        Test.stopTest();
    }

    // Tests saveDispatchDetails updates the dispatch fields and sets status to Dispatched
    @IsTest
    static void testSaveDispatchDetails_updatesFields() {
        createTestData();

        Sample_Request__c sr = new Sample_Request__c(
            Account__c = testAccount.Id,
            Product__c = testProduct.Id,
            Quantity__c = 2,
            Status__c = 'Requested',
            Address_Type__c = 'Corporate Address',
            Street_House_Number__c = '100 Corporate Blvd',
            City__c = 'Mumbai',
            Postal_Code__c = '400001'
        );
        insert sr;

        Date dispatchDate = Date.today().addDays(3);

        Test.startTest();
        SampleRequestController.saveDispatchDetails(
            sr.Id,
            'https://track.example.com/abc',
            dispatchDate,
            'BlueDart',
            'TRK-999'
        );
        Test.stopTest();

        Sample_Request__c updated = [
            SELECT Status__c, Tracking_Link__c, Dispatch_Due_Date__c,
                   Tracking_Number__c, Courier_Service_Provider__c
            FROM Sample_Request__c
            WHERE Id = :sr.Id
            LIMIT 1
        ];
        Assert.areEqual('Dispatched', updated.Status__c, 'Status should be Dispatched');
        Assert.areEqual('https://track.example.com/abc', updated.Tracking_Link__c, 'Tracking Link should match');
        Assert.areEqual(dispatchDate, updated.Dispatch_Due_Date__c, 'Dispatch Due Date should match');
        Assert.areEqual('TRK-999', updated.Tracking_Number__c, 'Tracking Number should match');
        Assert.areEqual('BlueDart', updated.Courier_Service_Provider__c, 'Courier should match');
    }

    // Tests saveDispatchDetails throws AuraHandledException when recordId is null
    @IsTest
    static void testSaveDispatchDetails_nullIdThrows() {
        Boolean thrown = false;
        Test.startTest();
        try {
            SampleRequestController.saveDispatchDetails(null, 'x', Date.today(), 'BlueDart', 'TRK');
        } catch (AuraHandledException e) {
            thrown = true;
        }
        Test.stopTest();
        Assert.isTrue(thrown, 'AuraHandledException should be thrown for null recordId');
    }

    // ---- Dispatch email (template Sample_Dispatch_Customer) ----

    private static Sample_Request__c insertDraftRequest(Id contactId) {
        Sample_Request__c sr = new Sample_Request__c(
            Account__c = testAccount.Id,
            Contact__c = contactId,
            Status__c = 'Draft',
            Quantity__c = 2,
            Address_Type__c = 'Corporate Address',
            Street_House_Number__c = '100 Corporate Blvd',
            City__c = 'Mumbai',
            Postal_Code__c = '400001'
        );
        insert sr;
        return sr;
    }

    @IsTest
    static void testSaveDispatchDetails_noContactReturnsWarning() {
        createTestData();
        Sample_Request__c sr = insertDraftRequest(null);

        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        String result = SampleRequestController.saveDispatchDetails(sr.Id, 'https://track.example.com/a', Date.today(), 'BlueDart', 'TRK-1');
        Assert.areEqual(0, Limits.getEmailInvocations() - before, 'no email without a Contact');
        Test.stopTest();

        Assert.areEqual('No email sent: this Sample Request has no Contact selected.', result, 'warning text');
        Assert.areEqual('Dispatched', [SELECT Status__c FROM Sample_Request__c WHERE Id = :sr.Id].Status__c, 'dispatch still saved');
    }

    @IsTest
    static void testSaveDispatchDetails_contactWithoutEmailReturnsWarning() {
        createTestData();
        Sample_Request__c sr = insertDraftRequest(testContact.Id);

        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        String result = SampleRequestController.saveDispatchDetails(sr.Id, null, Date.today(), 'BlueDart', 'TRK-2');
        Assert.areEqual(0, Limits.getEmailInvocations() - before, 'no email without a Contact email');
        Test.stopTest();

        Assert.areEqual('No email sent: the Contact has no email address on their record.', result, 'warning text');
        Assert.areEqual('Dispatched', [SELECT Status__c FROM Sample_Request__c WHERE Id = :sr.Id].Status__c, 'dispatch still saved');
    }

    @IsTest
    static void testSaveDispatchDetails_sendsTemplatedEmailToContact() {
        createTestData();
        testContact.Email = 'dispatch.contact@pgpglass.test';
        update testContact;
        Sample_Request__c sr = insertDraftRequest(testContact.Id);

        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        String result = SampleRequestController.saveDispatchDetails(sr.Id, 'https://track.example.com/a', Date.today(), 'BlueDart', 'TRK-3');
        Assert.areEqual(1, Limits.getEmailInvocations() - before, 'one templated customer email');
        Test.stopTest();

        Assert.isNull(result, 'null means the email was sent');
        Assert.areEqual('Dispatched', [SELECT Status__c FROM Sample_Request__c WHERE Id = :sr.Id].Status__c, 'status');
    }

    // The "send failure -> 'Email send failed: ...' warning" branch cannot be forced from a test:
    // it needs a failing Messaging result (see DEPENDENCIES in the work report).
}