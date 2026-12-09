public with sharing class CountryMetadataController {

    @AuraEnabled(cacheable=true)
    public static List<String> getCountryNames() {
        List<Country_Meta_Data__mdt> countries = [SELECT MasterLabel FROM Country_Meta_Data__mdt ORDER BY MasterLabel ASC];
        List<String> countryNames = new List<String>();
        for (Country_Meta_Data__mdt country : countries) {
            countryNames.add(country.MasterLabel);
        }
        return countryNames;
    }

    @AuraEnabled(cacheable=true)
    public static List<String> getRegionsForCountry(String countryName) {
        List<Region_Meta_Data__mdt> regions = [
            SELECT MasterLabel 
            FROM Region_Meta_Data__mdt 
            WHERE Mapped_Country__c = :countryName ORDER BY MasterLabel ASC
        ];
        List<String> regionNames = new List<String>();
        for (Region_Meta_Data__mdt region : regions) {
            regionNames.add(region.MasterLabel);
        }
        return regionNames;
    }
    @AuraEnabled(cacheable=true)
    Public static List<String> getCountryRegionAPI(String Country, String region){
        List<String> countryRegion = new List<String>();
        Map<String, country_Meta_Data__mdt> countryMap = country_Meta_Data__mdt.getAll();
        For(country_Meta_Data__mdt rec : countryMap.values()){
            If(rec.MasterLabel == Country){
                countryRegion.add(rec.DeveloperName);
                break;
            }
        }
        Map<String, Region_Meta_Data__mdt> regionMap = Region_Meta_Data__mdt.getAll();
        For(Region_Meta_Data__mdt rec : regionMap.values()){
            If(rec.MasterLabel == region && rec.Mapped_Country__c == Country){
                countryRegion.add(rec.Sap_Code__c);
                break;
            }
        }
        return countryRegion;
	}
    
    @AuraEnabled(cacheable=true)
    Public static String getRegionAPI(String Country, String region){
        List<String> countryRegion = new List<String>();
         Map<String, Region_Meta_Data__mdt> regionMap = Region_Meta_Data__mdt.getAll();
        string retvalue = '';
        For(Region_Meta_Data__mdt rec : regionMap.values()){
            If(rec.MasterLabel == region && rec.Mapped_Country__c == Country){
                countryRegion.add(rec.Sap_Code__c);
                retvalue = rec.Sap_Code__c; 
            }
        }
        return retvalue;
	}
    
    @AuraEnabled(cacheable=true)
    Public static String getCountryAPI(String Country, String region){
        List<String> countryRegion = new List<String>();
        Map<String, country_Meta_Data__mdt> countryMap = country_Meta_Data__mdt.getAll();
        string retvalue = '';
        For(country_Meta_Data__mdt rec : countryMap.values()){
            If(rec.MasterLabel == Country){
                countryRegion.add(rec.DeveloperName);
                retvalue = rec.DeveloperName; 
            }
        }
        return retvalue; 
	}
    
    @AuraEnabled(cacheable=true)
    Public static String getCountryName(String CountryAPI){
        Map<String, country_Meta_Data__mdt> countryMap = country_Meta_Data__mdt.getAll();
        string retvalue = '';
        For(country_Meta_Data__mdt rec : countryMap.values()){
            If(rec.DeveloperName == CountryAPI){
                retvalue = rec.MasterLabel; 
            }
        }
        return retvalue; 
	}
    
    @AuraEnabled(cacheable=true)
    Public static String getRegionName(String CountryAPI, String RegionAPI){
        // Match on Mapped_Country__c/Sap_Code__c values rather than reconstructing
        // a DeveloperName - record names can be sanitized/truncated and won't
        // always equal "<CountryAPI>_<RegionAPI>" literally.
        String countryName = getCountryName(CountryAPI);
        if (String.isBlank(countryName)) {
            return '';
        }
        Map<String, Region_Meta_Data__mdt> regionMap = Region_Meta_Data__mdt.getAll();
        String returnVal = '';
        For(Region_Meta_Data__mdt rec : regionMap.values()){
            If(rec.Mapped_Country__c == countryName && rec.Sap_Code__c == RegionAPI){
                returnVal = rec.MasterLabel;
                break;
            }
        }
        return returnVal;
	}
}