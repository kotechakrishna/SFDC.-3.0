/**
* ─────────────────────────────────────────────────────────────────────────────────────────────────
* @Author         PwC India
* @Class          PopulateParentAccountTest
* @CreatedDateBy  07/03/2025
* @CreatedBy	  Purvi Dewangan
* ──────────────────────────────────────────────────────────────────────────────────────────────────
*/
@isTest
public class PopulateParentAccountTest {

     @testSetup
    public static void setup(){
       Map<String,Schema.RecordTypeInfo> s= Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName();
        System.debug(s);
        Id entity = s.get('Parent_Entity').getRecordTypeId();
        Id branch = s.get('Branch').getRecordTypeId();
        
        Account acc1 = new Account(Name='TestAccount1',Country__c='India',Region__c = 'Madhya Pradesh',RecordTypeId=entity);
        insert acc1;
        Account acc2 = new Account(Name='TestAccount2',Partner_Function_Grouping__c='BP01',Country__c='India',Region__c = 'Goa',RecordTypeId=branch,parentId= acc1.Id, Sold_To__c='Yes');
        insert acc2;
        
    }
    
    @isTest
    public static void populateAccountParent(){
        Account acc = [Select Id,Name from Account where Name='TestAccount2' limit 1];
        Opportunity opp1 = new Opportunity(
            Name = acc.Name + 'TestOpportunity',
            StageName = 'Prospect',
            CloseDate = System.today().addMonths(1),
            AccountId = acc.Id,
            Status__c='Gathering Inputs',
        	Lob__c = 'CP');
        
        Test.startTest();
        insert opp1;
        Test.stopTest();
        Opportunity opp = [Select Id,Account__r.Name from Opportunity];
        System.AssertEquals('TestAccount1',opp.Account__r.Name,'Parent Account is populated');
    }
}