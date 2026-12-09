@isTest
private class OpportunityContactRolesControllerTest {

    @isTest
    static void endToEnd() {
        Account a = new Account(Name = 'Branch A');
        insert a;

        Contact direct = new Contact(FirstName = 'D', LastName = 'Irect', AccountId = a.Id, Contact_Role__c = 'Decision Maker');
        Contact related = new Contact(FirstName = 'R', LastName = 'Elated', Contact_Role__c = 'Influencer');
        insert new List<Contact>{ direct, related };

        insert new AccountContactRelation(AccountId = a.Id, ContactId = related.Id, Roles = 'Decision Maker;Influencer');

        Opportunity opp = new Opportunity(Name = 'Opp', StageName = 'Prospecting', CloseDate = Date.today().addDays(30), AccountId = a.Id);
        insert opp;

        Test.startTest();
        List<OpportunityContactRolesController.ContactRow> eligible =
            OpportunityContactRolesController.getEligibleContacts(opp.Id);

        List<Map<String, Object>> selections = new List<Map<String, Object>>();
        for (OpportunityContactRolesController.ContactRow r : eligible) {
            selections.add(new Map<String, Object>{ 'contactId' => r.contactId, 'roles' => r.roles });
        }
        OpportunityContactRolesController.createContactRoles(opp.Id, selections);

        List<OpportunityContactRolesController.OcrRow> rows =
            OpportunityContactRolesController.getContactRoles(opp.Id);
        Test.stopTest();

        System.assertEquals(2, eligible.size(), 'should include direct + ACR contact');
        System.assertEquals(2, rows.size(), 'should have created 2 OCRs');
        Boolean foundMulti = false;
        for (OpportunityContactRolesController.OcrRow r : rows) {
            if (r.roles != null && r.roles.contains(';')) { foundMulti = true; }
        }
        System.assert(foundMulti, 'multi-role string should land in Roles__c');
    }
}