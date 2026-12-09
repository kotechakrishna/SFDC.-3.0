/**
 * Tax and import tariff per customer country (28-Oct-2026) from Custom Metadata Quote_Tax_Setting__mdt:
 * the row whose Country_Code__c matches the customer's country (Opportunity Account Country__c, code or
 * name), else the Is_Default__c row, else GST 18 % / no tariff. Used for the Tax % / Tariff % defaults
 * in Configure Quote and the tax / tariff lines of the Price Quotation PDF and approval email.
 */
public with sharing class QuoteTaxSettings {

    public class Setting {
        @AuraEnabled public String country { get; set; }
        @AuraEnabled public String taxLabel { get; set; }
        @AuraEnabled public Decimal taxPercent { get; set; }
        @AuraEnabled public String tariffLabel { get; set; }
        @AuraEnabled public Decimal tariffPercent { get; set; }
    }

    public static Setting forQuote(Id quoteId) {
        List<Quote> rows = quoteId == null ? new List<Quote>() :
            [SELECT Opportunity.Account.Country__c FROM Quote WHERE Id = :quoteId LIMIT 1];
        return forCountry(rows.isEmpty() ? null : QuoteApproverService.countryCode(rows[0].Opportunity?.Account?.Country__c));
    }

    public static Setting forCountry(String code) {
        Quote_Tax_Setting__mdt match;
        Quote_Tax_Setting__mdt fallback;
        for (Quote_Tax_Setting__mdt m : Quote_Tax_Setting__mdt.getAll().values()) {
            if (String.isNotBlank(code) && code.equalsIgnoreCase(m.Country_Code__c)) {
                match = m;
            } else if (m.Is_Default__c) {
                fallback = m;
            }
        }
        Quote_Tax_Setting__mdt m = match != null ? match : fallback;
        Setting s = new Setting();
        s.country = code;
        s.taxLabel = (m == null || String.isBlank(m.Tax_Label__c)) ? 'GST' : m.Tax_Label__c;
        s.taxPercent = (m == null || m.Tax_Percent__c == null) ? 18 : m.Tax_Percent__c;
        s.tariffLabel = (m == null || String.isBlank(m.Tariff_Label__c)) ? 'Import Tariff' : m.Tariff_Label__c;
        s.tariffPercent = (m == null || m.Tariff_Percent__c == null) ? 0 : m.Tariff_Percent__c;
        return s;
    }
}