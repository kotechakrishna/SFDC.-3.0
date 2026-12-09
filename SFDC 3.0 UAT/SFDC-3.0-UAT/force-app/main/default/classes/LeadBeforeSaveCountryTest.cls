/**
 * LeadBeforeSaveCountryTest
 * -------------------------
 * Covers the Country__c / CountryCode / StateCode synchronisation in the Lead_Before_Save flow.
 * Country__c has a field default (CASE over $User.CountryCode) that may or may not be applied to
 * Apex inserts that omit it, so no test depends on either behaviour: expected results hold
 * in both cases. The LeadSource default ('Direct') is not asserted here.
 * Test data uses valid KAM_Country ISO codes and valid Address-settings state codes
 * (IN/GJ, LK/CM) only.
 */
@isTest
private class LeadBeforeSaveCountryTest {

    private static final String RUNNING_USER_COUNTRY = 'IN';

    @TestSetup
    static void setup() {
        String uniq = 'lbsc' + DateTime.now().getTime() + Math.abs(Crypto.getRandomInteger());
        insert new User(
            FirstName = 'LBS', LastName = 'CountryUser',
            Email = uniq + '@example.com.invalid',
            Username = uniq + '@example.com.lbsctest',
            Alias = 'lbsc',
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            CountryCode = RUNNING_USER_COUNTRY,
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1].Id
        );
    }

    private static User countryUser() {
        return [SELECT Id, CountryCode FROM User WHERE Alias = 'lbsc' AND Username LIKE '%lbsctest' LIMIT 1];
    }

    private static Lead buildLead(String lastName) {
        return new Lead(
            LastName = lastName,
            Company = 'LBS Co ' + lastName,
            Lead_Type__c = 'Existing Product',
            LOB__c = 'Food & Beverages (FB)',
            LeadSource = 'Website'
        );
    }

    private static Lead reload(Id leadId) {
        return [SELECT Id, Country__c, CountryCode, StateCode, State, LeadSource, Status FROM Lead WHERE Id = :leadId];
    }

    @isTest
    static void testRunningUserHasExpectedCountryCode() {
        Assert.areEqual(RUNNING_USER_COUNTRY, countryUser().CountryCode, 'Setup user must carry a CountryCode.');
    }

    @isTest
    static void testCreateWithCountryPicklistSyncsCountryCode() {
        Lead l = buildLead('PicklistLK');
        l.Country__c = 'LK';

        Test.startTest();
        System.runAs(countryUser()) {
            insert l;
        }
        Test.stopTest();

        Lead saved = reload(l.Id);
        Assert.areEqual('LK', saved.Country__c, 'Country__c must be kept.');
        Assert.areEqual('LK', saved.CountryCode, 'CountryCode must follow Country__c on create.');
    }

    @isTest
    static void testCreateWithOnlyCountryCodeFillsCountryPicklist() {
        Lead l = buildLead('CodeUS');
        l.CountryCode = 'US';

        Test.startTest();
        System.runAs(countryUser()) {
            insert l;
        }
        Test.stopTest();

        Lead saved = reload(l.Id);
        Assert.areEqual('US', saved.Country__c, 'Blank Country__c must be filled from CountryCode.');
        Assert.areEqual('US', saved.CountryCode, 'Explicit CountryCode must not be replaced by the user country.');
    }

    @isTest
    static void testCountryCodeNotInPicklistIsNotSynced() {
        // HK is on the "not in standard country picklist" list: no sync, CountryCode falls back to the user's.
        Lead l = buildLead('ExcludedHK');
        l.Country__c = 'HK';

        Test.startTest();
        System.runAs(countryUser()) {
            insert l;
        }
        Test.stopTest();

        Lead saved = reload(l.Id);
        Assert.areEqual('HK', saved.Country__c, 'Country__c must be kept.');
        Assert.areEqual(RUNNING_USER_COUNTRY, saved.CountryCode, 'Excluded code must not be copied; user country is the fallback.');
    }

    @isTest
    static void testCreateWithoutAnyCountryFallsBackToUserCountry() {
        Lead l = buildLead('NoCountry');

        Test.startTest();
        System.runAs(countryUser()) {
            insert l;
        }
        Test.stopTest();

        Lead saved = reload(l.Id);
        Assert.areEqual(RUNNING_USER_COUNTRY, saved.CountryCode, 'Blank CountryCode defaults to the user country.');
        Assert.areEqual(RUNNING_USER_COUNTRY, saved.Country__c, 'Blank Country__c is filled from the user country.');
    }

    @isTest
    static void testUpdateChangingCountryPicklistSyncsCountryCode() {
        Lead l = buildLead('UpdateChange');
        l.Country__c = 'LK';
        insert l;
        Assert.areEqual('LK', reload(l.Id).CountryCode, 'Precondition: created in LK.');

        Test.startTest();
        System.runAs(countryUser()) {
            Lead toUpdate = new Lead(Id = l.Id, Country__c = 'US');
            update toUpdate;
        }
        Test.stopTest();

        Assert.areEqual('US', reload(l.Id).CountryCode, 'Changing Country__c must re-sync CountryCode.');
    }

    @isTest
    static void testUpdateWithUnchangedCountryLeavesCountryCodeAlone() {
        Lead l = buildLead('UpdateSame');
        l.Country__c = 'LK';
        insert l;

        Test.startTest();
        System.runAs(countryUser()) {
            // CountryCode is edited directly while Country__c is untouched: the flow must not overwrite it.
            Lead toUpdate = new Lead(Id = l.Id, CountryCode = 'US', Description = 'country untouched');
            update toUpdate;
        }
        Test.stopTest();

        Lead saved = reload(l.Id);
        Assert.areEqual('LK', saved.Country__c, 'Country__c must be unchanged.');
        Assert.areEqual('US', saved.CountryCode, 'CountryCode must not be re-synced when Country__c did not change.');
    }

    // ---------------- State handling and field-default interplay ----------------

    private static Lead insertLead(Lead l) {
        System.runAs(countryUser()) {
            insert l;
        }
        return reload(l.Id);
    }

    @isTest
    static void testUpdateChangingCountryClearsState() {
        Lead l = buildLead('StateClear');
        l.Country__c = 'IN';
        l.CountryCode = 'IN';
        l.StateCode = 'GJ';
        insertLead(l);
        Assert.areEqual('GJ', reload(l.Id).StateCode, 'Precondition: state kept on create.');

        Test.startTest();
        System.runAs(countryUser()) {
            update new Lead(Id = l.Id, Country__c = 'AE');
        }
        Test.stopTest();

        Lead saved = reload(l.Id);
        Assert.areEqual('AE', saved.CountryCode, 'CountryCode follows the new Country__c.');
        Assert.isNull(saved.StateCode, 'A state of the old country must be cleared.');
        Assert.isNull(saved.State, 'State text must be cleared too.');
    }

    @isTest
    static void testUpdateWithoutCountryChangeKeepsState() {
        Lead l = buildLead('StateKeep');
        l.Country__c = 'IN';
        l.CountryCode = 'IN';
        l.StateCode = 'GJ';
        insertLead(l);

        Test.startTest();
        System.runAs(countryUser()) {
            update new Lead(Id = l.Id, Description = 'no country change');
        }
        Test.stopTest();

        Lead saved = reload(l.Id);
        Assert.areEqual('IN', saved.CountryCode);
        Assert.areEqual('GJ', saved.StateCode, 'State must be kept when Country__c is unchanged.');
    }

    @isTest
    static void testCreateWithMismatchedCountryAndCodeClearsState() {
        Lead l = buildLead('Mismatch');
        l.Country__c = 'AE';
        l.CountryCode = 'IN';
        l.StateCode = 'GJ';

        Lead saved = insertLead(l);

        Assert.areEqual('AE', saved.Country__c, 'An explicit Country__c wins.');
        Assert.areEqual('AE', saved.CountryCode, 'CountryCode is synced to Country__c.');
        Assert.isNull(saved.StateCode, 'The Indian state is invalid for AE and must be cleared.');
        Assert.isNull(saved.State);
    }

    @isTest
    static void testCreateSuppliedCountryCodeBeatsFieldDefaultOrUserCountry() {
        // Running user country is IN. A supplied CountryCode 'LK' must win whether Country__c is
        // omitted (field default (user country) may or may not apply) or equals the user's country.
        Lead omitted = buildLead('CodeOmitted');
        omitted.CountryCode = 'LK';
        omitted.StateCode = 'CM';
        Lead sameAsUser = buildLead('CodeSameAsUser');
        sameAsUser.Country__c = 'IN';
        sameAsUser.CountryCode = 'LK';

        Lead savedOmitted = insertLead(omitted);
        Lead savedSameAsUser = insertLead(sameAsUser);

        Assert.areEqual('LK', savedOmitted.Country__c);
        Assert.areEqual('LK', savedOmitted.CountryCode);
        Assert.areEqual('CM', [SELECT StateCode FROM Lead WHERE Id = :omitted.Id].StateCode, 'A valid LK state is kept.');
        Assert.areEqual('LK', savedSameAsUser.Country__c, 'Country__c equal to the user country is replaced by the supplied code.');
        Assert.areEqual('LK', savedSameAsUser.CountryCode);
    }

    @isTest
    static void testCreateWithBothBlankUsesUserCountry() {
        Lead saved = insertLead(buildLead('BothBlank'));

        Assert.areEqual(RUNNING_USER_COUNTRY, saved.CountryCode);
        Assert.areEqual(RUNNING_USER_COUNTRY, saved.Country__c);
    }

    @isTest
    static void testCreateWithMatchingCountryCodeAndStateIsUnchanged() {
        Lead l = buildLead('Matching');
        l.Country__c = 'IN';
        l.CountryCode = 'IN';
        l.StateCode = 'GJ';

        Lead saved = insertLead(l);

        Assert.areEqual('IN', saved.Country__c);
        Assert.areEqual('IN', saved.CountryCode);
        Assert.areEqual('GJ', saved.StateCode, 'State is kept when Country__c and CountryCode already match.');
    }

    @isTest
    static void testCreateWithCountryNotInPicklistLeavesStateUntouched() {
        // HK is excluded from the sync: CountryCode / StateCode stay as supplied.
        Lead l = buildLead('HkState');
        l.Country__c = 'HK';
        l.CountryCode = 'IN';
        l.StateCode = 'GJ';

        Lead saved = insertLead(l);

        Assert.areEqual('HK', saved.Country__c);
        Assert.areEqual(RUNNING_USER_COUNTRY, saved.CountryCode, 'No sync for HK; the supplied/user country remains.');
        Assert.areEqual('GJ', saved.StateCode, 'State is not cleared when no sync happens.');
    }

    @isTest
    static void testBulkCreateSyncsEachLead() {
        List<String> codes = new List<String>{ 'LK', 'US', 'IN' };
        List<Lead> leads = new List<Lead>();
        for (Integer i = 0; i < 200; i++) {
            Lead l = buildLead('Bulk' + i);
            l.Country__c = codes[Math.mod(i, codes.size())];
            leads.add(l);
        }

        Test.startTest();
        System.runAs(countryUser()) {
            insert leads;
        }
        Test.stopTest();

        Integer mismatches = 0;
        for (Lead saved : [SELECT Country__c, CountryCode FROM Lead WHERE LastName LIKE 'Bulk%']) {
            if (saved.Country__c != saved.CountryCode) {
                mismatches++;
            }
        }
        Assert.areEqual(200, [SELECT COUNT() FROM Lead WHERE LastName LIKE 'Bulk%'], 'All leads should be inserted.');
        Assert.areEqual(0, mismatches, 'Every lead must have CountryCode equal to Country__c.');
    }
}