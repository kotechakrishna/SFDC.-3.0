@isTest
public class CountryMetadataControllerTest {

    @isTest
    static void testGetCountryNames() {
        // Setup
        List<Country_Meta_Data__mdt> countries = new List<Country_Meta_Data__mdt>();

        // Create custom metadata records
        countries.add(new Country_Meta_Data__mdt(
            MasterLabel = 'Afghanistan',
            DeveloperName = 'AF'
        ));
        countries.add(new Country_Meta_Data__mdt(
            MasterLabel = 'Albania',
            DeveloperName = 'AL'
        ));

        // Use Metadata API to insert custom metadata records
        List<Metadata.CustomMetadata> metadataRecords = new List<Metadata.CustomMetadata>();
        
        for (Country_Meta_Data__mdt country : countries) {
            // Create a CustomMetadata object
            Metadata.CustomMetadata record = new Metadata.CustomMetadata();
            record.fullName = country.DeveloperName;
            record.label = country.MasterLabel;
            metadataRecords.add(record);
        }
/*
        // Use Metadata API to insert
        List<Metadata.SaveResult> results = Metadata.Operations.insert(metadataRecords);
        
        for (Metadata.SaveResult result : results) {
            if (result.isSuccess()) {
                System.debug('Successfully inserted: ' + result.fullName);
            } else {
                System.debug('Error inserting: ' + result.getErrors()[0].getMessage());
            }
        }  */

        // Test
        Test.startTest();
        List<String> countryNames = CountryMetadataController.getCountryNames();
        List<String> region = CountryMetadataController.getRegionsForCountry('Afghanistan');
        List<String> regionApi = CountryMetadataController.getCountryRegionAPI('Afghanistan', 'Bihar');
        Test.stopTest();

        // Verify
        System.assertEquals(250, countryNames.size());
        System.assert(countryNames.contains('Afghanistan'));
        System.assert(countryNames.contains('Albania'));
    }
}