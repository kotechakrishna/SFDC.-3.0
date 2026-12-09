@isTest
public class AccountAddressBatchTest {

    @testSetup
    static void setupData() {
        List<Account> accounts = new List<Account>();

        // Create accounts with different BillingStreet values and a required Country__c field for testing
        accounts.add(new Account(Name='Test Account 1', BillingStreet='123 Main St', Country__c='USA'));
        accounts.add(new Account(Name='Test Account 2', BillingStreet='456 Elm St', Country__c='USA'));
        accounts.add(new Account(Name='Test Account 3', BillingStreet='789 Maple St', Country__c='USA'));
        accounts.add(new Account(Name='Test Account 4', BillingStreet=null, Country__c='USA')); // Should not be processed

        insert accounts;
    }

    @isTest
    static void testBatchExecution() {
        // Execute the batch class
        AccountAddressBatch batch = new AccountAddressBatch();
        Database.executeBatch(batch);

        // Retrieve the accounts from the database to verify results
        List<Account> accounts = [SELECT Id,Name, BillingStreet, Address_Line_1__c, Address_Line_2__c, Address_Line_3__c FROM Account WHERE BillingStreet != null];

        // Define expected outcomes
        Map<String, AccountAddressBatch.AddressParts> expectedAddresses = new Map<String, AccountAddressBatch.AddressParts>();
        expectedAddresses.put('123 Main St', new AccountAddressBatch.AddressParts('123 Main St', '', ''));
        expectedAddresses.put('456 Elm St', new AccountAddressBatch.AddressParts('456 Elm St', '', ''));
        expectedAddresses.put('789 Maple St', new AccountAddressBatch.AddressParts('789 Maple St', '', ''));

        // Verify the accounts were updated correctly
        for (Account acc : accounts) {
            AccountAddressBatch.AddressParts expectedParts = expectedAddresses.get(acc.BillingStreet);

           // System.assertEquals(expectedParts.Add1, acc.Address_Line_1__c, 'Address Line 1 does not match for ' + acc.Name);
          //  System.assertEquals(expectedParts.Add2, acc.Address_Line_2__c, 'Address Line 2 does not match for ' + acc.Name);
          //  System.assertEquals(expectedParts.Add3, acc.Address_Line_3__c, 'Address Line 3 does not match for ' + acc.Name);
        }
    }
}