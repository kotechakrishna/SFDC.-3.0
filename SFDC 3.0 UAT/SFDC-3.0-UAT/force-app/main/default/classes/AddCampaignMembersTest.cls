/**
* ─────────────────────────────────────────────────────────────────────────────────────────────────
* @Author         PwC India
* @Class          AddCampaignMembersTest
* @CreatedDateBy  05/03/2025
* @CreatedBy	  Purvi Dewangan
* ──────────────────────────────────────────────────────────────────────────────────────────────────
*/
@isTest
public class AddCampaignMembersTest {

    @testSetup
    public static void setup(){
        Map<String,Schema.RecordTypeInfo> s= Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName();
        System.debug(s);
        Id entity = s.get('Parent_Entity').getRecordTypeId();
        Id branch = s.get('Branch').getRecordTypeId();

        List<Lead> leadLst = new List<Lead>();
        Lead lrec1 = new Lead(
            FirstName = 'Test',
            LastName = 'Lead 01',
            Company = 'ABC company',
            Country__c = 'India',
            LOB__c = 'CP',
            Region__c = 'Goa',
            Lead_Type__c = 'New Product Development'
        );        
        leadLst.add(lrec1);
        
       Lead lrec2 = new Lead(
            FirstName = 'Test',
            LastName = 'Lead 02',
            Company = 'ABC company',
            Country__c = 'India',
            LOB__c = 'PH',
            Region__c = 'Madhya Pradesh',
            Lead_Type__c = 'New Product Development'
        );        
        leadLst.add(lrec2);
        
        Lead lrec3 = new Lead(
            FirstName = 'Test',
            LastName = 'Lead 03',
            Company = 'ABC company',
            Country__c = 'India',
            LOB__c = 'CP',
            Region__c = 'Madhya Pradesh',
            Lead_Type__c = 'New Product Development'
        );        
        leadLst.add(lrec3);
        
        insert leadLst;
        
        List<Account> accLst = new List<Account>();
        Account acc1 = new Account(Name='TestAccount1',Country__c='India',Region__c = 'Madhya Pradesh', sold_To__c='Yes',RecordTypeId = branch,AccountNumber = 'CUST001', Partner_Function_Grouping__c='BP01');
        accLst.add(acc1);
        Account acc2 = new Account(Name='TestAccount2',Country__c='India',Region__c = 'Goa',sold_To__c='Yes',RecordTypeId = branch,AccountNumber = 'CUST002', Partner_Function_Grouping__c='BP01');
        accLst.add(acc2);
        insert accLst;
        
        List<Opportunity> oppLst = new List<Opportunity>();
        Opportunity opp1 = new Opportunity(
            Name = accLst[0].Name + 'TestOpportunity',
            StageName = 'Prospect',
            CloseDate = System.today().addMonths(1),
            AccountId = accLst[0].Id,
            Status__c='Gathering Inputs',
        	Lob__c = 'CP');
        oppLst.add(opp1);
        Opportunity opp2 = new Opportunity(
            Name = accLst[1].Name + 'TestOpportunity',
            StageName = 'Prospect',
            CloseDate = System.today().addMonths(1),
            AccountId = accLst[1].Id,
            Status__c='Gathering Inputs',
        	Lob__c = 'PH');
        oppLst.add(opp2);
        insert oppLst;
        
        List<Contact> conLst = new List<Contact>();
         Contact c1 = new Contact(
             FirstName = 'true',
        	LastName = 'Test',
             AccountId = accLst[0].Id
         );
        conLst.add(c1);
        Contact c2 = new Contact(
             FirstName = 'true',
        	LastName = 'Test',
            AccountId = accLst[1].Id
         );
        conLst.add(c2);
        insert conLst;
    }
    
    @isTest
    public static void createCampaign(){
        List<Campaign> camplst = new List<Campaign>();
        Campaign camp1 = new Campaign(
        	Name = 'Test1',
            Region__c = 'Madhya Pradesh',
            Line_Of_Business__c = 'CP',
            isActive=true
        );
        camplst.add(camp1);
        Campaign camp2 = new Campaign(
        	Name = 'Test2',
            Region__c = 'Madhya Pradesh',
            isActive=true
        );
        camplst.add(camp2);
        Campaign camp3 = new Campaign(
        	Name = 'Test3',
            Line_Of_Business__c = 'PH',
            isActive=true
        );
        camplst.add(camp3);
       Test.startTest();
        insert camplst;
       Test.stopTest();
//System.assertEquals(2, [Select Id from CampaignMember where CampaignId =:camplst[0].Id].size(),'1 lead and 1 contact must be added.');
        
    }
}