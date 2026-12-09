@isTest
public class PopulateAccountNameTest {
	@testSetup
    public static void setup(){
       Map<String,Schema.RecordTypeInfo> s= Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName();
        System.debug(s);
        Id entity = s.get('Parent_Entity').getRecordTypeId();
        Id branch = s.get('Branch').getRecordTypeId();
        
        Account acc1 = new Account(Name='TestAccount1',Country__c='India',Region__c = 'Madhya Pradesh',RecordTypeId=entity);
        insert acc1;
        Account acc2 = new Account(Name='TestAccount2',Sold_To__c='Yes',Partner_Function_Grouping__c='BP01',Country__c='India',Region__c = 'Goa',RecordTypeId=branch,parentId= acc1.Id);
        insert acc2;
        
        
        Opportunity opp1 = new Opportunity(
            Name = acc2.Name + 'TestOpportunity',
            StageName = 'Prospect',
            CloseDate = System.today().addMonths(1),
            AccountId = acc2.Id,
            Status__c='Gathering Inputs',
        	Lob__c = 'CP');
        
        insert opp1;
    }
    
     @isTest
    public static void populateAccountParent(){
        Opportunity opp = [Select Id,Name,Account__r.Name from Opportunity where Name like '%TestOpportunity' limit 1];
        Quote quote1 = new Quote(
            Name = opp.Name + 'TestQuote',
        	OpportunityId = opp.Id);
        
        Test.startTest();
        insert quote1;
        Test.stopTest();
        
        Quote quote = [Select Id,Account_Name__r.Name from Quote];
        System.AssertEquals(opp.Account__r.Name,quote.Account_Name__r.Name,'Parent Account is populated');
    }
}