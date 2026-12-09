@isTest
private class ACRRowServiceTest {

    private static String firstRole() {
        List<Schema.PicklistEntry> entries = AccountContactRelation.Roles.getDescribe().getPicklistValues();
        for (Schema.PicklistEntry pe : entries) {
            if (pe.isActive()) {
                return pe.getValue();
            }
        }
        return null;
    }

    private static String firstContactRole() {
        for (Schema.PicklistEntry pe : Contact.Contact_Role__c.getDescribe().getPicklistValues()) {
            if (pe.isActive()) {
                return pe.getValue();
            }
        }
        return null;
    }

    private static String firstCountry() {
        for (Schema.PicklistEntry pe : Account.Country__c.getDescribe().getPicklistValues()) {
            if (pe.isActive()) {
                return pe.getValue();
            }
        }
        return null;
    }

    private static String uniq() {
        return String.valueOf(Crypto.getRandomLong());
    }

    @isTest
    static void getRows_returnsOneRowPerContactAccountPair() {
        String tag = uniq();
        String role = firstRole();
        String country = firstCountry();

        List<Account> accts = new List<Account>{
            new Account(Name = 'A1-' + tag, Country__c = country),
            new Account(Name = 'A2-' + tag, Country__c = country),
            new Account(Name = 'A3-' + tag, Country__c = country)
        };
        insert accts;

        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < 3; i++) {
            contacts.add(new Contact(
                LastName = 'Last' + i + '-' + tag,
                Email = 'c' + i + '.' + tag + '@example.com',
                Phone = '555000' + i,
                MobilePhone = '555100' + i,
                Contact_Role__c = firstContactRole(),
                AccountId = accts[0].Id
            ));
        }
        insert contacts;

        List<AccountContactRelation> extra = new List<AccountContactRelation>();
        for (Contact c : contacts) {
            extra.add(new AccountContactRelation(
                AccountId = accts[1].Id,
                ContactId = c.Id,
                Roles = role
            ));
        }
        insert extra;

        Test.startTest();
        List<AccountContactRoleService> both = ACRRowService.getRowsForAccounts(new List<Id>{ accts[0].Id, accts[1].Id });
        List<AccountContactRoleService> second = ACRRowService.getRowsForAccounts(new List<Id>{ accts[1].Id });
        List<AccountContactRoleService> empty = ACRRowService.getRowsForAccounts(new List<Id>{ accts[2].Id });
        Test.stopTest();

        System.assertEquals(6, both.size(), '3 contacts x 2 accounts');
        System.assertEquals(3, second.size(), '3 contacts on second account');
        System.assertEquals(0, empty.size(), 'Account with no contacts');

        Map<Id, Contact> contactById = new Map<Id, Contact>([
            SELECT Id, Name, Email, Phone, MobilePhone, Contact_Role__c FROM Contact WHERE Id IN :contacts
        ]);
        Map<Id, Account> acctById = new Map<Id, Account>(accts);
        Map<Id, AccountContactRelation> acrById = new Map<Id, AccountContactRelation>([
            SELECT Id, Roles FROM AccountContactRelation WHERE ContactId IN :contacts
        ]);

        Set<String> pairs = new Set<String>();
        for (AccountContactRoleService row : both) {
            Contact c = contactById.get(row.contactId);
            System.assertNotEquals(null, c, 'Row contact must be a test contact');
            System.assertEquals(c.Name, row.contactName);
            System.assertEquals(c.Email, row.email);
            System.assertEquals(c.Phone, row.phone);
            if (String.isNotBlank(acrById.get(row.acrId).Roles)) {
                System.assertEquals(null, row.contactRole, 'Relationship Role row must not show Contact Role');
                System.assertEquals(acrById.get(row.acrId).Roles, row.role);
            } else {
                System.assertEquals(c.Contact_Role__c, row.contactRole, 'Non-ACR-role row shows Contact Role');
                System.assertEquals(null, row.role);
            }
            System.assertEquals(c.MobilePhone, row.mobilePhone);
            System.assertEquals(acctById.get(row.accountId).Name, row.accountName);
            if (row.accountId == accts[1].Id) {
                System.assertEquals(role, row.role, 'Role set on the secondary relation');
            }
            pairs.add(row.contactId + '|' + row.accountId);
        }
        System.assertEquals(6, pairs.size(), 'Every contact/account pair appears exactly once');

        Set<Id> secondContactIds = new Set<Id>();
        for (AccountContactRoleService row : second) {
            System.assertEquals(accts[1].Id, row.accountId);
            secondContactIds.add(row.contactId);
        }
        System.assertEquals(new Map<Id, Contact>(contacts).keySet(), secondContactIds);
    }

    @isTest
    static void getRowsForAccounts_returnsRows() {
        Account a = new Account(Name = 'AuraAcct-' + uniq(), Country__c = firstCountry());
        insert a;
        insert new Contact(LastName = 'Aura', AccountId = a.Id);
        List<AccountContactRoleService> rows = ACRRowService.getRowsForAccounts(new List<Id>{ a.Id });
        System.assertEquals(1, rows.size());
        System.assertEquals(0, ACRRowService.getRowsForAccounts(null).size());
    }

    @isTest
    static void getBranchRows_returnsContactsOfBranchAccountsOnly() {
        String tag = uniq();
        Account parent = new Account(Name = 'Parent-' + tag, Country__c = firstCountry());
        insert parent;
        Account branch = new Account(Name = 'Branch-' + tag, Country__c = firstCountry(), ParentId = parent.Id);
        Account other = new Account(Name = 'Other-' + tag, Country__c = firstCountry());
        insert new List<Account>{ branch, other };
        insert new List<Contact>{
            new Contact(LastName = 'InBranch', AccountId = branch.Id),
            new Contact(LastName = 'InOther', AccountId = other.Id),
            new Contact(LastName = 'InParent', AccountId = parent.Id)
        };

        List<AccountContactRoleService> rows = ACRRowService.getBranchRows(parent.Id);

        System.assertEquals(1, rows.size(), 'Only branch account contacts are returned');
        System.assertEquals(branch.Id, rows[0].accountId);
        System.assertEquals(0, ACRRowService.getBranchRows(other.Id).size(), 'Account without branches');
    }
}