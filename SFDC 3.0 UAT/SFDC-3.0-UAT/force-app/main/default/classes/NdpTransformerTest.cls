@isTest
public class NdpTransformerTest {

    @isTest
    static void testTransformNdp() {
        
        RecordType accountRecordType = [SELECT Id FROM RecordType WHERE SObjectType = 'Account' AND DeveloperName = 'Parent_Entity' LIMIT 1];
        
        // Create an Entity Account with specific field values
        Account entityAccount = new Account(
            Name = 'Entity Account',
            CurrencyIsoCode = 'INR',
            RecordTypeId = accountRecordType.Id,
            //Account_Status__c = 'Active',
            Country__c = 'India'
        );
        insert entityAccount;
                //Create an Account
      RecordType accountRecordTypeBranch = [SELECT Id FROM RecordType WHERE SObjectType = 'Account' AND DeveloperName = 'Branch' LIMIT 1];
        
      Account testAccount = new Account(Name = 'Test Account 1', 
                                        AccountNumber = 'CUST001',
                                        Country__c = 'India', 
                                        Region__c = 'Goa',
                                        CurrencyIsoCode = 'INR',
                                        ParentId = entityAccount.Id,
                                        RecordTypeId = accountRecordTypeBranch.Id,
                                        Partner_Function_Grouping__c = 'BP01', 
                                        SAP_Error__c = 'Some Error');
        insert testAccount;

        // Create a related Ship to Party
        Account shipToParty = new Account(
            Name = 'Test Ship To Account',
            AccountNumber = '789012',
            Country__c = 'India'
        );
        insert shipToParty;
        
        
        // Retrieve the Opportunity Record Type ID for 'Existing_Product_Accessories'
        RecordType opportunityRecordType = [SELECT Id FROM RecordType WHERE SObjectType = 'Opportunity' AND DeveloperName = 'Existing_Product_Accessories' LIMIT 1];
        
        // Create Opportunity with old stage under the branch account
        Opportunity testOpp = new Opportunity(
            Name = 'Test Opportunity',
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            AccountId = testAccount.Id,
            LoB__c = 'CP',
            Sold_to_Party__c= testAccount.Id,
            Distributor_Channel_SAP__c = '01',
            Sales_Org__c = '1100',
            Division__c='00',
            RecordTypeId = opportunityRecordType.Id
        );
        insert testOpp;
        System.assertNotEquals(null, testOpp.Id, 'Opportunity Id Should not be null');

        // Act
        NpdWrapper result = NdpTransformer.transformNdp(testOpp);

        // Assert
        System.assertNotEquals(null, result, 'The result should not be null.');
        System.assertEquals(testOpp.Id, result.Opportunity_Id, 'The Opportunity_Id should be set correctly.');
       // System.assertEquals(testAccount.AccountNumber, result.CUSTOMER_CODE, 'The CUSTOMER_CODE should match the AccountNumber from the Opportunity.');
        System.assertEquals(testOpp.Sales_Org__c, result.sales_org, 'The sales_org should match the Opportunity Sales Org.');
        System.assertEquals(testOpp.Division__c, result.division, 'The division should match the Opportunity Division.');
       // System.assertEquals(shipToParty.AccountNumber, result.Ship_to, 'The Ship_to should match the AccountNumber from Ship_to_Party__c.');
        System.assertEquals(IntegrationSetup.NDP_OPP_TRANSC_TYPE, result.Transaction_Type, 'The Transaction_Type should match the expected constant value.');

        // Check additional fields for completeness
        System.assertEquals(null, result.RFQ_ORD, 'The RFQ_ORD should be null since it is not set in the transformNdp method.');
        System.assertEquals(null, result.Stage, 'The Stage should be null since it is not set in the transformNdp method.');
    }
}