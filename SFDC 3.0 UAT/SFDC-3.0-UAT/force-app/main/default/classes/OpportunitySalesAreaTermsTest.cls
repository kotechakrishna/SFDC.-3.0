/**
 * acc-credit-fields AC1 / AC2 / AC3: Opportunity Sales Org / Payment Terms / Inco Terms come from the Opportunity's Sales Area.
 *  - Opportunity_Before_Save: Sales Area picked (matching Opp Sales Org hint, else oldest active); Sales Org / channel / Division /
 *    Payment Terms / Inco Terms filled from it, Z035 for Sales Org 4100 without Sales Area terms; user values kept; the Account's
 *    retired Sales_Org__c / Payment_Terms__c / Inco_Terms__c are never read; Parent Entity accounts get no default.
 *  - Sales_Area_After_Save_Sync_Opportunities: a Sales Area change of Sales Org / Payment Terms / Inco Terms updates its open
 *    pre-award Opportunities (Payment / Inco Terms only when the Opportunity value is blank or still the old Sales Area value).
 *  - After_Account_Save no longer pushes those three Account fields to Opportunities (Line of Business / Storage Terms still pushed).
 *
 * Fixture rules: every Opportunity DML runs the heavy Opportunity automation, so each test has ONE Opportunity insert and at most
 * ONE fixture update before Test.startTest(). Accounts have no SAP code (a Payment / Inco Terms change on an SAP-coded Account
 * would submit it for approval, UFRS Account-58).
 */
@IsTest
private class OpportunitySalesAreaTermsTest {

    static Integer seq = 0;

    static Id accountRt(String devName) {
        return Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get(devName).getRecordTypeId();
    }

    static Account newBranch(String label) {
        seq++;
        return new Account(Name = 'OSAT ' + label + ' ' + seq, Country__c = 'IN', RecordTypeId = accountRt('Branch'),
            Accout_Status__c = 'Prospect');
    }

    static Sales_Area__c newArea(Account acc, String org, String channel, String division, String terms, String inco) {
        Sales_Area__c sa = new Sales_Area__c(Account__c = acc.Id, Sales_Org__c = org, Distribution_Channel__c = channel,
            Division__c = division, Incoterm_Location__c = 'Mumbai');
        if (terms != null) { sa.Payment_Terms__c = terms; }
        if (inco != null) { sa.Inco_Terms__c = inco; }
        return sa;
    }

    // Existing Product / Accessories Opportunity as it is saved on create (Prospect / Gathering Inputs)
    static Opportunity existingOpp(Account acc, String name) {
        return new Opportunity(Name = name, AccountId = acc.Id,
            RecordTypeId = Schema.SObjectType.Opportunity.getRecordTypeInfosByDeveloperName().get('Existing_Product_Accessories').getRecordTypeId(),
            StageName = 'Prospect', Status__c = 'Gathering Inputs', CloseDate = Date.today().addDays(30));
    }

    static Opportunity npdOpp(Account acc, String name) {
        return NpdRfqStatusTestData.buildNpdOpp(acc, name, null);
    }

    static Map<Id, Opportunity> reload(List<Opportunity> opps) {
        return new Map<Id, Opportunity>([
            SELECT Id, Sales_Area__c, Sales_Org__c, Distributor_Channel_SAP__c, Division__c, Payment_Terms__c, Inco_Terms__c,
                   StageName, LoB__c, Storage_Terms_SAP__c
            FROM Opportunity WHERE Id IN :opps
        ]);
    }

    // Every Sales Area fixture is inserted with the new-Sales-Area defaults off and Sales Office blank: Sales_Office__c depends on Sales_Org__c
    // and the Sales Group / Office defaults depend on the running user, so a changing Sales Org in the tests must not meet a stale office.
    // Also covers Sales Org 4100 without Payment Terms (the Z035 default is off).
    static void insertAreasWithoutDefaults(List<Sales_Area__c> areas) {
        Flow_On_Off_Settings__c skip = new Flow_On_Off_Settings__c(SetupOwnerId = UserInfo.getUserId(), Skip_Account_Flows__c = true);
        insert skip;
        insert areas;
        delete skip;
    }

    static void assertTerms(Opportunity opp, String org, String payment, String inco, String message) {
        Assert.areEqual(org, opp.Sales_Org__c, message + ' - Sales Org');
        Assert.areEqual(payment, opp.Payment_Terms__c, message + ' - Payment Terms');
        Assert.areEqual(inco, opp.Inco_Terms__c, message + ' - Inco Terms');
    }

    // ---------------------------------------------------------------- AC1: Opportunity save

    @IsTest
    static void opportunityTakesOrgChannelDivisionAndTermsFromItsSalesArea() { // AC1
        Account acc = newBranch('Terms');
        // the retired Account fields carry different values: they must never be read
        acc.Sales_Org__c = '5100';
        acc.Payment_Terms__c = 'Z020';
        acc.Inco_Terms__c = 'CIF';
        insert acc;
        Sales_Area__c sa = newArea(acc, '1100', '01', '00', 'Z010', 'FOB');
        insertAreasWithoutDefaults(new List<Sales_Area__c>{ sa });
        Opportunity opp = existingOpp(acc, 'OSAT AC1');

        Test.startTest();
        insert opp;
        Test.stopTest();

        Opportunity saved = reload(new List<Opportunity>{ opp }).get(opp.Id);
        Assert.areEqual(sa.Id, saved.Sales_Area__c, 'The Account Sales Area is selected');
        assertTerms(saved, '1100', 'Z010', 'FOB', 'Values come from the Sales Area, not the Account');
        Assert.areEqual('01', saved.Distributor_Channel_SAP__c);
        Assert.areEqual('00', saved.Division__c);
    }

    @IsTest
    static void accountTermsWithoutSalesAreaLeaveOpportunityBlank() { // AC1
        Account acc = newBranch('No Sales Area');
        acc.Sales_Org__c = '2100';
        acc.Payment_Terms__c = 'Z020';
        acc.Inco_Terms__c = 'CIF';
        insert acc;
        Opportunity opp = existingOpp(acc, 'OSAT AC1 no area');

        Test.startTest();
        insert opp;
        Test.stopTest();

        Opportunity saved = reload(new List<Opportunity>{ opp }).get(opp.Id);
        Assert.isNull(saved.Sales_Area__c, 'No Sales Area on the Account');
        assertTerms(saved, null, null, null, 'Account values are not copied');
    }

    @IsTest
    static void salesOrgHintPicksMatchingSalesAreaElseOldestActive() { // AC1
        Account acc = newBranch('Hint');
        insert acc;
        Sales_Area__c inactiveOldest = newArea(acc, '5100', '01', '00', null, null);
        inactiveOldest.Deactive__c = true;
        Sales_Area__c oldActive = newArea(acc, '2100', '01', '00', 'Z010', 'FOB');
        Sales_Area__c newerMatching = newArea(acc, '1100', '01', '00', 'Z020', 'CIF');
        insertAreasWithoutDefaults(new List<Sales_Area__c>{ inactiveOldest, oldActive, newerMatching });
        Test.setCreatedDate(inactiveOldest.Id, DateTime.now().addDays(-3));
        Test.setCreatedDate(oldActive.Id, DateTime.now().addDays(-2));
        Opportunity withHint = existingOpp(acc, 'OSAT hint match');
        withHint.Sales_Org__c = '1100';
        Opportunity noHint = existingOpp(acc, 'OSAT no hint');
        Opportunity missHint = existingOpp(acc, 'OSAT hint no match');
        missHint.Sales_Org__c = '9100';

        Test.startTest();
        insert new List<Opportunity>{ withHint, noHint, missHint };
        Test.stopTest();

        Map<Id, Opportunity> saved = reload(new List<Opportunity>{ withHint, noHint, missHint });
        Assert.areEqual(newerMatching.Id, saved.get(withHint.Id).Sales_Area__c, 'The Sales Area matching the Opp Sales Org wins over an older one');
        assertTerms(saved.get(withHint.Id), '1100', 'Z020', 'CIF', 'Matching Sales Area values');
        Assert.areEqual(oldActive.Id, saved.get(noHint.Id).Sales_Area__c, 'No hint: oldest ACTIVE Sales Area (the older inactive one is skipped)');
        assertTerms(saved.get(noHint.Id), '2100', 'Z010', 'FOB', 'Oldest active Sales Area values');
        Assert.areEqual(oldActive.Id, saved.get(missHint.Id).Sales_Area__c, 'Hint without a matching Sales Area falls back to the oldest active');
    }

    @IsTest
    static void userEnteredPaymentAndIncoTermsAreNotOverwritten() { // AC1
        Account acc = newBranch('User Terms');
        insert acc;
        insertAreasWithoutDefaults(new List<Sales_Area__c>{ newArea(acc, '1100', '01', '00', 'Z010', 'FOB') });
        Opportunity opp = existingOpp(acc, 'OSAT user terms');
        opp.Payment_Terms__c = 'Z030';
        opp.Inco_Terms__c = 'EXW';

        Test.startTest();
        insert opp;
        Test.stopTest();

        assertTerms(reload(new List<Opportunity>{ opp }).get(opp.Id), '1100', 'Z030', 'EXW', 'Negotiated values are kept');
    }

    @IsTest
    static void parentEntityOpportunityDoesNotPickTheEntitySalesArea() { // AC1
        // An Opportunity created on a Parent Entity is re-pointed to its child Branch (Opportunity_Entity_To_Branch_Account);
        // the Entity's own Sales Area must not be picked (it would not belong to the Branch and fail the Sales Area lookup filter).
        Account entity = new Account(Name = 'OSAT Entity', Country__c = 'IN', RecordTypeId = accountRt('Parent_Entity'),
            Accout_Status__c = 'Prospect');
        insert entity;
        insertAreasWithoutDefaults(new List<Sales_Area__c>{ newArea(entity, '2100', '02', 'CP', 'Z020', 'CIF') });
        Opportunity opp = existingOpp(entity, 'OSAT on entity');

        Test.startTest();
        insert opp;
        Test.stopTest();

        Opportunity saved = reload(new List<Opportunity>{ opp }).get(opp.Id);
        Id ownerId = [SELECT AccountId FROM Opportunity WHERE Id = :opp.Id].AccountId;
        Account owner = [SELECT RecordType.DeveloperName FROM Account WHERE Id = :ownerId];
        Assert.areEqual('Branch', owner.RecordType.DeveloperName, 'Precondition: the Opportunity was re-pointed to the Branch');
        Assert.isNull(saved.Sales_Area__c, 'The Entity Sales Area is not picked for the Branch Opportunity');
        assertTerms(saved, null, null, null, 'No default from the Entity Sales Area');
    }

    // ---------------------------------------------------------------- AC2: Z035

    @IsTest
    static void salesOrg4100WithoutSalesAreaTermsGetsZ035() { // AC2
        Account noTerms = newBranch('4100 no terms');
        Account withTerms = newBranch('4100 terms');
        Account otherOrg = newBranch('1100 no terms');
        Account noArea = newBranch('4100 no area');
        Account userTerms = newBranch('4100 user terms');
        insert new List<Account>{ noTerms, withTerms, otherOrg, noArea, userTerms };
        insertAreasWithoutDefaults(new List<Sales_Area__c>{
            newArea(noTerms, '4100', '01', '00', null, null),
            newArea(withTerms, '4100', '01', '00', 'Z010', null),
            newArea(otherOrg, '1100', '01', '00', null, null),
            newArea(userTerms, '4100', '01', '00', null, null)
        });
        Opportunity oNoTerms = existingOpp(noTerms, 'OSAT 4100 no terms');
        Opportunity oWithTerms = existingOpp(withTerms, 'OSAT 4100 terms');
        Opportunity oOtherOrg = existingOpp(otherOrg, 'OSAT 1100 no terms');
        Opportunity oNoArea = existingOpp(noArea, 'OSAT 4100 hint no area');
        oNoArea.Sales_Org__c = '4100';
        Opportunity oUserTerms = existingOpp(userTerms, 'OSAT 4100 user terms');
        oUserTerms.Payment_Terms__c = 'Z020';
        List<Opportunity> opps = new List<Opportunity>{ oNoTerms, oWithTerms, oOtherOrg, oNoArea, oUserTerms };

        Test.startTest();
        insert opps;
        Test.stopTest();

        Map<Id, Opportunity> saved = reload(opps);
        Assert.areEqual('Z035', saved.get(oNoTerms.Id).Payment_Terms__c, 'Sales Org 4100 without Sales Area terms: Cash In Advance');
        Assert.areEqual('Z010', saved.get(oWithTerms.Id).Payment_Terms__c, 'Sales Area terms win over Z035');
        Assert.isNull(saved.get(oOtherOrg.Id).Payment_Terms__c, 'Other Sales Orgs get no default');
        Assert.areEqual('Z035', saved.get(oNoArea.Id).Payment_Terms__c, 'Opportunity Sales Org 4100 without a Sales Area also gets Z035');
        Assert.areEqual('Z020', saved.get(oUserTerms.Id).Payment_Terms__c, 'A user-entered value is not overwritten');
    }

    // ---------------------------------------------------------------- AC3: Sales Area change pushes to open Opportunities

    @IsTest
    static void salesAreaChangeUpdatesOpenOpportunitiesAndKeepsNegotiatedTerms() { // AC3
        Account a = newBranch('Sync A');
        Account b = newBranch('Sync B');
        Account c = newBranch('Sync C');
        insert new List<Account>{ a, b, c };
        Sales_Area__c saA = newArea(a, '1100', '01', '00', 'Z010', 'FOB');
        Sales_Area__c saB = newArea(b, '1100', '01', '00', null, null);
        Sales_Area__c saC = newArea(c, '1100', '01', '00', 'Z010', 'FOB');
        insertAreasWithoutDefaults(new List<Sales_Area__c>{ saA, saB, saC });
        Opportunity inherited = existingOpp(a, 'OSAT inherited');
        Opportunity negotiated = existingOpp(a, 'OSAT negotiated');
        negotiated.Payment_Terms__c = 'Z030';
        negotiated.Inco_Terms__c = 'EXW';
        Opportunity blank = existingOpp(b, 'OSAT blank terms');
        Opportunity orgOnly = existingOpp(c, 'OSAT org only');
        List<Opportunity> opps = new List<Opportunity>{ inherited, negotiated, blank, orgOnly };
        insert opps;
        Map<Id, Opportunity> before = reload(opps);
        assertTerms(before.get(inherited.Id), '1100', 'Z010', 'FOB', 'Precondition inherited');
        assertTerms(before.get(blank.Id), '1100', null, null, 'Precondition blank');

        Test.startTest();
        update new List<Sales_Area__c>{
            new Sales_Area__c(Id = saA.Id, Sales_Org__c = '2100', Payment_Terms__c = 'Z020', Inco_Terms__c = 'CIF'),
            new Sales_Area__c(Id = saB.Id, Payment_Terms__c = 'Z020', Inco_Terms__c = 'CIF'),
            new Sales_Area__c(Id = saC.Id, Sales_Org__c = '5100')
        };
        Test.stopTest();

        Map<Id, Opportunity> after = reload(opps);
        assertTerms(after.get(inherited.Id), '2100', 'Z020', 'CIF', 'Opp value still equal to the old Sales Area value follows the change');
        assertTerms(after.get(negotiated.Id), '2100', 'Z030', 'EXW', 'Sales Org follows, negotiated terms are kept');
        assertTerms(after.get(blank.Id), '1100', 'Z020', 'CIF', 'Blank Opp terms are filled');
        assertTerms(after.get(orgOnly.Id), '5100', 'Z010', 'FOB', 'Only the Sales Org changed: terms untouched');
    }

    @IsTest
    static void postAwardAndClosedOpportunitiesAreNotUpdated() { // AC3
        Account acc = newBranch('Stages');
        insert acc;
        Sales_Area__c sa = newArea(acc, '1100', '01', '00', 'Z010', 'FOB');
        insertAreasWithoutDefaults(new List<Sales_Area__c>{ sa });
        Opportunity open = existingOpp(acc, 'OSAT open');
        Opportunity sampling = npdOpp(acc, 'OSAT sampling');
        Opportunity commercialized = npdOpp(acc, 'OSAT commercialized');
        Opportunity hold = npdOpp(acc, 'OSAT hold');
        List<Opportunity> opps = new List<Opportunity>{ open, sampling, commercialized, hold };
        insert opps;
        update new List<Opportunity>{
            new Opportunity(Id = sampling.Id, StageName = 'Sampling'),
            new Opportunity(Id = commercialized.Id, StageName = 'Commercialized'),
            new Opportunity(Id = hold.Id, StageName = 'Hold')
        };
        Map<Id, Opportunity> before = reload(opps);
        Assert.areEqual('Sampling', before.get(sampling.Id).StageName, 'Precondition: post-award stage');
        Assert.areEqual('Commercialized', before.get(commercialized.Id).StageName, 'Precondition: closed won stage');
        Assert.areEqual('Hold', before.get(hold.Id).StageName, 'Precondition: closed stage');
        assertTerms(before.get(sampling.Id), '1100', 'Z010', 'FOB', 'Precondition sampling terms');

        Test.startTest();
        update new Sales_Area__c(Id = sa.Id, Sales_Org__c = '2100', Payment_Terms__c = 'Z020', Inco_Terms__c = 'CIF');
        Test.stopTest();

        Map<Id, Opportunity> after = reload(opps);
        assertTerms(after.get(open.Id), '2100', 'Z020', 'CIF', 'Control: the open pre-award Opportunity is updated');
        assertTerms(after.get(sampling.Id), '1100', 'Z010', 'FOB', 'Post-award (Sampling) keeps its terms');
        assertTerms(after.get(commercialized.Id), '1100', 'Z010', 'FOB', 'Closed Won (Commercialized) keeps its terms');
        assertTerms(after.get(hold.Id), '1100', 'Z010', 'FOB', 'Closed (Hold) keeps its terms');
    }

    @IsTest
    static void skipAccountFlowsSettingStopsTheSalesAreaPush() { // AC3
        Account acc = newBranch('Skip');
        insert acc;
        Sales_Area__c sa = newArea(acc, '1100', '01', '00', 'Z010', 'FOB');
        insertAreasWithoutDefaults(new List<Sales_Area__c>{ sa });
        Opportunity opp = existingOpp(acc, 'OSAT skip');
        insert opp;
        insert new Flow_On_Off_Settings__c(SetupOwnerId = UserInfo.getUserId(), Skip_Account_Flows__c = true);

        Test.startTest();
        update new Sales_Area__c(Id = sa.Id, Sales_Org__c = '2100', Payment_Terms__c = 'Z020', Inco_Terms__c = 'CIF');
        Test.stopTest();

        assertTerms(reload(new List<Opportunity>{ opp }).get(opp.Id), '1100', 'Z010', 'FOB', 'Skip flag: the Opportunity is not touched');
        Assert.areEqual('Z020', [SELECT Payment_Terms__c FROM Sales_Area__c WHERE Id = :sa.Id].Payment_Terms__c, 'The Sales Area save itself succeeds');
    }

    @IsTest
    static void accountTermChangeNoLongerTouchesOpportunitiesButLobAndStorageStillDo() { // AC3
        Account acc = newBranch('Account push');
        acc.Line_of_Business__c = 'Cosmetic & Perfume (CP)';
        acc.Storage_Terms_SAP__c = '014-DAY';
        acc.Sales_Org__c = '2100';
        acc.Payment_Terms__c = 'Z020';
        acc.Inco_Terms__c = 'CIF';
        insert acc;
        insertAreasWithoutDefaults(new List<Sales_Area__c>{ newArea(acc, '1100', '01', '00', 'Z010', 'FOB') });
        Opportunity opp = existingOpp(acc, 'OSAT account push');
        insert opp;
        Opportunity before = reload(new List<Opportunity>{ opp }).get(opp.Id);
        assertTerms(before, '1100', 'Z010', 'FOB', 'Precondition');
        Assert.areEqual('014-DAY', before.Storage_Terms_SAP__c, 'Precondition: Storage Terms copied from the Account on create');

        Test.startTest();
        update new Account(Id = acc.Id, Sales_Org__c = '5100', Payment_Terms__c = 'Z050', Inco_Terms__c = 'EXW',
            Line_of_Business__c = 'Pharma (PH)', Storage_Terms_SAP__c = '090-DAY');
        Test.stopTest();

        Opportunity after = reload(new List<Opportunity>{ opp }).get(opp.Id);
        assertTerms(after, '1100', 'Z010', 'FOB', 'Account Sales Org / Payment / Inco Terms changes do not reach the Opportunity');
        Assert.areEqual('090-DAY', after.Storage_Terms_SAP__c, 'Storage Terms are still pushed from the Account');
        Assert.areEqual('Pharma (PH)', after.LoB__c, 'Line of Business is still pushed from the Account');
    }

    @IsTest
    static void bulkSalesAreaChangeUpdatesTwoHundredOpportunities() { // AC3
        Account acc = newBranch('Bulk');
        insert acc;
        Sales_Area__c sa = newArea(acc, '1100', '01', '00', 'Z010', 'FOB');
        insertAreasWithoutDefaults(new List<Sales_Area__c>{ sa });
        List<Opportunity> opps = new List<Opportunity>();
        for (Integer i = 0; i < 200; i++) {
            opps.add(existingOpp(acc, 'OSAT bulk ' + i));
        }
        insert opps;

        Test.startTest();
        update new Sales_Area__c(Id = sa.Id, Payment_Terms__c = 'Z020');
        Test.stopTest();

        Assert.areEqual(200, [SELECT COUNT() FROM Opportunity WHERE Sales_Area__c = :sa.Id AND Payment_Terms__c = 'Z020' AND Inco_Terms__c = 'FOB'],
            'All 200 Opportunities get the new Payment Terms and keep the Inco Terms');
    }
}