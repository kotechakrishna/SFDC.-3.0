@IsTest
private class QuoteApproverServiceTest {

    /** pgp sandbox data rules - same setup as the other Configure Quote tests. */
    private static Quote buildQuote(String lob) {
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
        Account acct = new Account(Name = 'SI2 Matrix Test', Country__c = country, Partner_Function_Grouping__c = grouping,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId());
        insert acct;
        Opportunity opp = new Opportunity(Name = 'Matrix Opp', AccountId = acct.Id, StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30));
        insert opp;
        update new Opportunity(Id = opp.Id, LoB__c = lob);
        Quote q = new Quote(Name = 'Matrix Opp_Ver1', OpportunityId = opp.Id);
        insert q;
        return [SELECT Id, Opportunity.LoB__c, Opportunity.Account.Country__c FROM Quote WHERE Id = :q.Id];
    }

    @IsTest
    static void findsApproversFromMatrixAndAssignsThem() {
        Quote q = buildQuote('Food & Beverages (FB)');
        String lob = q.Opportunity.LoB__c;
        String code = QuoteApproverService.countryCode(q.Opportunity.Account.Country__c);
        System.assertNotEquals(null, code, 'Customer country maps to a matrix country.');

        QuoteApproverService.Approvers none = QuoteApproverService.resolve(q.Id);
        // 0 matrix rows: falls back to running user's manager (or found=false when no manager)
        Id expectedManager = [SELECT ManagerId FROM User WHERE Id = :UserInfo.getUserId()].ManagerId;
        if (expectedManager != null) {
            System.assert(none.found, '0 rows with manager: falls back to manager');
            System.assertEquals(expectedManager, none.approver1Id);
        } else {
            System.assertEquals(false, none.found, '0 rows without manager: not found');
            System.assert(none.message != null, 'A clear message is returned.');
        }

        insert new User_Matrix__c(ObjectName__c = 'Quote', Process_Name__c = 'Quote Approval test', LOB__c = lob,
            Country__c = code, IsActive__c = true, Approver1__c = UserInfo.getUserId(),
            Approval_Level__c = 'Single level', Approver_Type__c = 'User');

        Test.startTest();
        QuoteApproverService.Approvers a = QuoteApproverService.assign(q.Id);
        Test.stopTest();

        System.assert(a.found, 'Matrix row found: ' + a.message);
        System.assertEquals(UserInfo.getUserId(), a.approver1Id);
        System.assertEquals(null, a.approver2Id, 'Only one approver in the matrix.');
        Quote after = [SELECT LOB_Approver_1__c, LOB_Approver_2__c, LOB_Approver_3__c FROM Quote WHERE Id = :q.Id];
        System.assertEquals(UserInfo.getUserId(), after.LOB_Approver_1__c);
        System.assertEquals(null, after.LOB_Approver_2__c, 'Only the approvers of the matrix row are filled.');
        System.assertEquals(null, after.LOB_Approver_3__c, 'Only the approvers of the matrix row are filled.');
        System.assertEquals(null, a.approver3Id);
    }

    @IsTest
    static void countryCodeAcceptsCodeOrName() {
        System.assertEquals('IN', QuoteApproverService.countryCode('IN'));
        System.assertEquals('IN', QuoteApproverService.countryCode('India'));
        System.assertEquals(null, QuoteApproverService.countryCode(null));
        System.assertEquals(null, QuoteApproverService.countryCode('Atlantis'));
    }

    @IsTest
    static void multipleRowsFallBackToManager() {
        Quote q = buildQuote('Food & Beverages (FB)');
        String lob = q.Opportunity.LoB__c;
        String code = QuoteApproverService.countryCode(q.Opportunity.Account.Country__c);

        insert new List<User_Matrix__c>{
            new User_Matrix__c(ObjectName__c = 'Quote', Process_Name__c = 'Quote Approval test A', LOB__c = lob,
                Country__c = code, IsActive__c = true, Approver1__c = UserInfo.getUserId(),
                Approval_Level__c = 'Single level', Approver_Type__c = 'User'),
            new User_Matrix__c(ObjectName__c = 'Quote', Process_Name__c = 'Quote Approval test B', LOB__c = lob,
                Country__c = code, IsActive__c = true, Approver1__c = UserInfo.getUserId(),
                Approval_Level__c = 'Single level', Approver_Type__c = 'User')
        };

        Test.startTest();
        QuoteApproverService.Approvers a = QuoteApproverService.resolve(q.Id);
        Test.stopTest();

        Id expectedManager = [SELECT ManagerId FROM User WHERE Id = :UserInfo.getUserId()].ManagerId;
        if (expectedManager != null) {
            System.assert(a.found, '2+ rows with manager: falls back to manager');
            System.assertEquals(expectedManager, a.approver1Id);
            System.assertEquals(null, a.approver2Id);
            System.assertEquals(null, a.approver3Id);
        } else {
            System.assertEquals(false, a.found, '2+ rows without manager: not found');
        }
    }

    @IsTest
    static void controllerReturnsApproversForTheDialog() {
        Quote q = buildQuote('Pharma (PH)');
        QuoteApproverService.Approvers a = ConfigureQuoteController.getQuoteApprovers(q.Id);
        // 0 rows: manager fallback or not found
        Id expectedManager = [SELECT ManagerId FROM User WHERE Id = :UserInfo.getUserId()].ManagerId;
        if (expectedManager != null) {
            System.assert(a.found, 'Manager fallback');
        } else {
            System.assertEquals(false, a.found);
        }
        System.assertEquals('Pharma (PH)', a.lob);
    }
}