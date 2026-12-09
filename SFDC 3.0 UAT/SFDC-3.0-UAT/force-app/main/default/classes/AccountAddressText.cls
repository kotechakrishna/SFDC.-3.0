/**
 * @description : Writes an Account's address as text in the order the Account page shows it (SAP order):
 *                Street 2, Street 3 / Street House Number / Postal Code City / Region, Country.
 *                Region and Country show their picklist labels, not the codes.
 *                Used for the Quote Bill To / Ship To and the Sales Order Bill To / Ship To address text.
 */
public with sharing class AccountAddressText {

    private static Map<String, String> countryLabels;
    private static Map<String, String> regionLabels;

    /**
    * @description : For each record, fills every key of partyByAddressField (the address text field) from the
    *                account in its value (the party lookup), or from fallbackField when that lookup is blank.
    *                No account clears the text. The text is cut to the field length.
    */
    public static void fill(List<SObject> records, Map<String, String> partyByAddressField, String fallbackField, String lineSeparator) {
        if (records == null || records.isEmpty()) {
            return;
        }
        Set<Id> accountIds = new Set<Id>();
        for (SObject r : records) {
            for (String partyField : partyByAddressField.values()) {
                accountIds.add(accountId(r, partyField, fallbackField));
            }
        }
        accountIds.remove(null);
        Map<Id, Account> accounts = accountIds.isEmpty() ? new Map<Id, Account>() : new Map<Id, Account>([
            SELECT Id, Address_Line_1__c, Address_Line_2__c, Address_Line_3__c, House_Number__c,
                Zip_Postal_Code__c, City__c, Country__c, Region_SAP__c
            FROM Account WHERE Id IN :accountIds WITH SYSTEM_MODE
        ]);
        Map<String, Schema.SObjectField> fieldMap = records[0].getSObjectType().getDescribe().fields.getMap();
        for (String addressField : partyByAddressField.keySet()) {
            Integer maxLength = fieldMap.get(addressField).getDescribe().getLength();
            for (SObject r : records) {
                Account a = accounts.get(accountId(r, partyByAddressField.get(addressField), fallbackField));
                String text = a == null ? '' : String.join(lines(a), lineSeparator);
                r.put(addressField, String.isBlank(text) ? null : text.abbreviate(maxLength));
            }
        }
    }

    /**
    * @description : The address lines of one account, blank lines left out.
    */
    public static List<String> lines(Account a) {
        List<String> result = new List<String>();
        addLine(result, ', ', new List<String>{ a.Address_Line_2__c, a.Address_Line_3__c });
        addLine(result, ' ', new List<String>{ a.Address_Line_1__c, a.House_Number__c });
        addLine(result, ' ', new List<String>{ a.Zip_Postal_Code__c, a.City__c });
        addLine(result, ', ', new List<String>{ regionLabel(a.Region_SAP__c), countryLabel(a.Country__c) });
        return result;
    }

    private static Id accountId(SObject r, String partyField, String fallbackField) {
        Id party = (Id) r.get(partyField);
        return party != null || fallbackField == null ? party : (Id) r.get(fallbackField);
    }

    private static void addLine(List<String> result, String separator, List<String> parts) {
        List<String> filled = new List<String>();
        for (String p : parts) {
            if (String.isNotBlank(p)) {
                filled.add(p.trim());
            }
        }
        if (!filled.isEmpty()) {
            result.add(String.join(filled, separator));
        }
    }

    private static String countryLabel(String code) {
        if (countryLabels == null) {
            countryLabels = labels(Account.Country__c.getDescribe().getPicklistValues());
        }
        return label(countryLabels, code);
    }

    private static String regionLabel(String code) {
        if (regionLabels == null) {
            regionLabels = labels(Account.Region_SAP__c.getDescribe().getPicklistValues());
        }
        return label(regionLabels, code);
    }

    private static String label(Map<String, String> labelsByValue, String code) {
        return String.isBlank(code) || !labelsByValue.containsKey(code) ? code : labelsByValue.get(code);
    }

    private static Map<String, String> labels(List<Schema.PicklistEntry> entries) {
        Map<String, String> result = new Map<String, String>();
        for (Schema.PicklistEntry e : entries) {
            result.put(e.getValue(), e.getLabel());
        }
        return result;
    }
}