@isTest
public class PGP_CompetitorDetailsControllerTest {

    @testSetup
    static void setupData() {
        // Create test Competitor records
        Competitor__c competitor1 = new Competitor__c(
            Name='Competitor 1', Competitor_Website__c='https://competitor1.com', Competitor_Country__c='USA',
            Product__c='Flint Bottle', PGP_Item_No__c='ITM-001', Packaging__c='Shrink Wrap',
            Material_No__c='MAT-100', Glass_Weight_in_Tonne__c=0.35, Type_of_Glass__c='Flint', Price__c=10.50
        );
        Competitor__c competitor2 = new Competitor__c(
            Name='Competitor 2', Competitor_Website__c='https://competitor2.com', Competitor_Country__c='France',
            Product__c='Amber Bottle', PGP_Item_No__c='ITM-002', Packaging__c='Carton',
            Material_No__c='MAT-200', Glass_Weight_in_Tonne__c=0.50, Type_of_Glass__c='Amber', Price__c=12.00
        );
        insert new List<Competitor__c> {competitor1, competitor2};

        // Create an Opportunity record
        Opportunity opp = new Opportunity(Name='Testinggg Opportunity', StageName='Prospect', Status__c='Gathering Inputs',Requirement_Type__c='Existing Product', CloseDate=Date.today());
        insert opp;

        // Create Opportunity_Competitor records
        Opportunity_Competitor__c oppCompetitor1 = new Opportunity_Competitor__c(Opportunity__c=opp.Id, Competitor__c=competitor1.Id, Lost_to__c=false, Competitor_bottle_price__c=100.00);
        Opportunity_Competitor__c oppCompetitor2 = new Opportunity_Competitor__c(Opportunity__c=opp.Id, Competitor__c=competitor2.Id, Lost_to__c=true, Competitor_bottle_price__c=150.00);
        insert new List<Opportunity_Competitor__c> {oppCompetitor1, oppCompetitor2};
    }

    @isTest
    static void testGetCompetitorList() {
        Test.startTest();
        List<Competitor__c> competitors = PGP_CompetitorDetailsController.getCompetitorList();
        Test.stopTest();

        System.assertEquals(2, competitors.size());
        System.assertEquals('Competitor 1', competitors[0].Name);
        System.assertNotEquals(null, competitors[0].Product__c);
        System.assertNotEquals(null, competitors[0].PGP_Item_No__c);
    }

    @isTest
    static void testGetOpportunityRelatedOppCompetitor() {
        Opportunity opp = [SELECT Id FROM Opportunity LIMIT 1];

        Test.startTest();
        List<PGP_CompetitorDetailsController.OpportunityCompetitorWrapper> competitors = PGP_CompetitorDetailsController.getOpportunityRelatedOppCompetitor(opp.Id);
        Test.stopTest();

        System.assertEquals(2, competitors.size());
        System.assertEquals('Competitor 1', competitors[0].Name);
        System.assertEquals('Competitor 2', competitors[1].Name);
        System.assertEquals(true, competitors[1].LostTo);
    }

    @isTest
    static void testCreateOpportunityCompetitor() {
        Opportunity opp = [SELECT Id FROM Opportunity LIMIT 1];
        Competitor__c comp = [SELECT Id FROM Competitor__c LIMIT 1];

        PGP_CompetitorDetailsController.OpportunityCompetitorWrapper wrapper = new PGP_CompetitorDetailsController.OpportunityCompetitorWrapper();
        wrapper.OpportunityId = opp.Id;
        wrapper.CompetitorId = comp.Id;
        wrapper.Name = 'New Competitor';
        wrapper.OriginCountry = 'USA';
        wrapper.Product = 'Product A';
        wrapper.Price = 500.00;
        wrapper.LostTo = false;
        wrapper.AdditionalComments = 'Test comment';
        wrapper.PGPItemNo = 'ITM-NEW';
        wrapper.Packaging = 'Pallet';
        wrapper.MaterialNo = 'MAT-NEW';
        wrapper.GlassWeight = '400g';
        wrapper.TypeOfGlass = 'Green';
        wrapper.Decoration = 'Yes';
        wrapper.IncoTerms = 'CIF';
        wrapper.SourceOfInformation = 'Customer meeting';
        wrapper.AnnualVolume = 1200.5;
        wrapper.EndCustomer = 'End Customer A';
        List<PGP_CompetitorDetailsController.OpportunityCompetitorWrapper> wrapperList = new List<PGP_CompetitorDetailsController.OpportunityCompetitorWrapper>{wrapper};

        Test.startTest();
        Boolean result = PGP_CompetitorDetailsController.createOpportunityCompetitor(JSON.serialize(wrapperList));
        Test.stopTest();

        System.assertEquals(true, result);

        List<Opportunity_Competitor__c> oppCompetitors = [
            SELECT Id, Name, Competitor_Product__c, PGP_Item_No__c, Packaging__c,
                   Material_No__c, Glass_Weight__c, Type_of_Glass__c, Decoration__c,
                   Inco_Terms__c, Source_of_Information__c, Annual_Volume__c, End_Customer__c
            FROM Opportunity_Competitor__c
            WHERE Opportunity__c = :opp.Id
        ];
        System.assertEquals(3, oppCompetitors.size());

        Opportunity_Competitor__c created = null;
        for (Opportunity_Competitor__c oc : oppCompetitors) {
            if (oc.Name == 'New Competitor') {
                created = oc;
                break;
            }
        }
        System.assertNotEquals(null, created);
        System.assertEquals('Product A', created.Competitor_Product__c);
        System.assertEquals('ITM-NEW', created.PGP_Item_No__c);
        System.assertEquals('Pallet', created.Packaging__c);
        System.assertEquals('MAT-NEW', created.Material_No__c);
        System.assertEquals('400g', created.Glass_Weight__c);
        System.assertEquals('Green', created.Type_of_Glass__c);
        System.assertEquals('Yes', created.Decoration__c);
        System.assertEquals('CIF', created.Inco_Terms__c);
        System.assertEquals('Customer meeting', created.Source_of_Information__c);
        System.assertEquals(1200.5, created.Annual_Volume__c);
        System.assertEquals('End Customer A', created.End_Customer__c);

        for (PGP_CompetitorDetailsController.OpportunityCompetitorWrapper w : PGP_CompetitorDetailsController.getOpportunityRelatedOppCompetitor(opp.Id)) {
            if (w.OppCompetitorId == created.Id) {
                System.assertEquals('CIF', w.IncoTerms);
                System.assertEquals('Customer meeting', w.SourceOfInformation);
                System.assertEquals(1200.5, w.AnnualVolume);
                System.assertEquals('End Customer A', w.EndCustomer);
            }
        }
    }

    @isTest
    static void testCompetitorCountryAppendsToMaster() {
        Opportunity opp = [SELECT Id FROM Opportunity LIMIT 1];
        Competitor__c comp = [SELECT Id FROM Competitor__c LIMIT 1];
        Schema.PicklistEntry entry = Competitor__c.Competitor_Countries__c.getDescribe().getPicklistValues()[0];

        PGP_CompetitorDetailsController.OpportunityCompetitorWrapper wrapper = new PGP_CompetitorDetailsController.OpportunityCompetitorWrapper();
        wrapper.OpportunityId = opp.Id;
        wrapper.CompetitorId = comp.Id;
        wrapper.Name = 'Country Competitor';
        wrapper.LostTo = false;
        wrapper.CompetitorCountry = entry.getLabel();

        Test.startTest();
        PGP_CompetitorDetailsController.createOpportunityCompetitor(JSON.serialize(new List<Object>{wrapper}));
        Test.stopTest();

        Opportunity_Competitor__c created = [SELECT Competitor_Country__c FROM Opportunity_Competitor__c WHERE Name = 'Country Competitor'];
        System.assertEquals(entry.getLabel(), created.Competitor_Country__c);
        Competitor__c master = [SELECT Competitor_Countries__c FROM Competitor__c WHERE Id = :comp.Id];
        System.assert(master.Competitor_Countries__c.split(';').contains(entry.getValue()), 'Country should be appended to master');
    }

    @isTest
    static void testGetCountryPicklistValues() {
        Test.startTest();
        List<String> countryValues = PGP_CompetitorDetailsController.getCountryPicklistValues();
        Test.stopTest();

        System.assertNotEquals(0, countryValues.size());
    }

    @isTest
    static void testGetIncoTermsOptions() {
        Test.startTest();
        List<Map<String, String>> options = PGP_CompetitorDetailsController.getIncoTermsOptions();
        Test.stopTest();

        Set<String> values = new Set<String>();
        for (Map<String, String> option : options) {
            values.add(option.get('value'));
        }
        System.assert(values.contains('CIF'), 'Inco Terms list should contain CIF');
    }

    @isTest
    static void testCreateForLeadAndAccount() {
        Lead ld = TestDataFactory.createTestLead();
        Account acc = new Account(Name = 'Competitor Info Account', Country__c = 'India', Region__c = 'Goa');
        insert acc;
        Competitor__c comp = [SELECT Id FROM Competitor__c LIMIT 1];

        List<PGP_CompetitorDetailsController.OpportunityCompetitorWrapper> wrappers = new List<PGP_CompetitorDetailsController.OpportunityCompetitorWrapper>();
        for (Id parentId : new List<Id>{ ld.Id, acc.Id }) {
            PGP_CompetitorDetailsController.OpportunityCompetitorWrapper w = new PGP_CompetitorDetailsController.OpportunityCompetitorWrapper();
            w.OpportunityId = parentId;
            w.CompetitorId = comp.Id;
            w.Name = 'Competitor 1';
            w.LostTo = false;
            wrappers.add(w);
        }

        Test.startTest();
        PGP_CompetitorDetailsController.createOpportunityCompetitor(JSON.serialize(new List<Object>{ wrappers[0] }));
        PGP_CompetitorDetailsController.createOpportunityCompetitor(JSON.serialize(new List<Object>{ wrappers[1] }));
        Test.stopTest();

        Opportunity_Competitor__c leadRow = [SELECT Lead__c, Account__c, Opportunity__c FROM Opportunity_Competitor__c WHERE Lead__c = :ld.Id];
        System.assertEquals(null, leadRow.Opportunity__c, 'Lead row must not get an Opportunity');
        Opportunity_Competitor__c accRow = [SELECT Account__c, Opportunity__c FROM Opportunity_Competitor__c WHERE Account__c = :acc.Id];
        System.assertEquals(null, accRow.Opportunity__c, 'Account row must not get an Opportunity');

        System.assertEquals(1, PGP_CompetitorDetailsController.getOpportunityRelatedOppCompetitor(ld.Id).size());
        System.assertEquals(1, PGP_CompetitorDetailsController.getOpportunityRelatedOppCompetitor(acc.Id).size());
    }
}