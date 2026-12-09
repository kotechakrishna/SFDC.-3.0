@IsTest
private class QuoteTaxSettingsTest {
    @IsTest
    static void countryRowElseDefault() {
        QuoteTaxSettings.Setting india = QuoteTaxSettings.forCountry('IN');
        System.assertEquals('GST', india.taxLabel);
        System.assertEquals(18, india.taxPercent);
        QuoteTaxSettings.Setting other = QuoteTaxSettings.forCountry('ZZ');
        System.assertNotEquals(null, other.taxPercent, 'Default row (or GST 18) for unknown countries.');
        System.assertNotEquals(null, other.tariffPercent);
        QuoteTaxSettings.Setting none = QuoteTaxSettings.forQuote(null);
        System.assertNotEquals(null, none.taxLabel);
    }
}