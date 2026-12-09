public without sharing class  PGP_CompetitorDetailsController {
    @AuraEnabled(cacheable=true)
    public static List<Competitor__c> getCompetitorList() {

        return [
            SELECT Id, Name, Competitor_Website__c, Competitor_Country__c,
                   Product__c, PGP_Item_No__c, Packaging__c, Material_No__c,
                   Glass_Weight_in_Tonne__c, Type_of_Glass__c, Decoration__c, Price__c,
                   Port_of_Arrival__c, Value_of_Business__c,
                   Speciality_Information__c, No_of_Furnance__c, Overall_Tons__c,
                   Inco_Terms__c, Source_of_Information__c,
                   Annual_Volume__c, End_Customer__c,
                   toLabel(Competitor_Countries__c)
            FROM Competitor__c
        ];

    }

    @AuraEnabled
    public static List<OpportunityCompetitorWrapper> getOpportunityRelatedOppCompetitor(String oppRecId) {
        System.debug('recordId'+oppRecId);
        List<Opportunity_Competitor__c> oppCompList = [
            SELECT Id, Name, Opportunity__c, Competitor_bottle_price__c, Competitor__c,
                   Competitor__r.Name, Country_of_Bottle_Origin__c, Competitor_Product__c,
                   Lost_to__c, Additional_Comments__c, Opportunity_Line_Item__c,
                   Opportunity_Line_Item__r.Product2.Name,
                   PGP_Item_No__c, Packaging__c, Material_No__c,
                   Glass_Weight__c, Type_of_Glass__c, Decoration__c,
                   Port_of_Arrival__c, Value_of_Business__c, Glass_Plant__c,
                   Speciality_Information__c, No_of_Furnance__c, Overall_Tons__c,
                   Target_Price__c, Competitor_Country__c, Inco_Terms__c, Source_of_Information__c,
                   Annual_Volume__c, End_Customer__c
            FROM Opportunity_Competitor__c
            WHERE Opportunity__c = :oppRecId
               OR Lead__c = :oppRecId
               OR Account__c = :oppRecId   // Account: all its competitors, incl. ones linked to an Opportunity (e.g. from Lead conversion)
        ];
        List<OpportunityCompetitorWrapper> oppCompetotorWrapperList = new List<OpportunityCompetitorWrapper>();
        for (Opportunity_Competitor__c op : oppCompList) {
            OpportunityCompetitorWrapper oppCompWrapper = new OpportunityCompetitorWrapper();
            oppCompWrapper.OppCompetitorId = op.Id;
            oppCompWrapper.OpportunityId = op.Opportunity__c;
            oppCompWrapper.CompetitorId = op.Competitor__c;
            oppCompWrapper.Name = op.Competitor__r.Name;
            oppCompWrapper.OriginCountry = op.Country_of_Bottle_Origin__c;
            oppCompWrapper.Product = op.Competitor_Product__c;
            oppCompWrapper.AdditionalComments = op.Additional_Comments__c;
            oppCompWrapper.Price = op.Competitor_bottle_price__c;
            oppCompWrapper.LostTo = op.Lost_to__c;
            oppCompWrapper.OliId = op.Opportunity_Line_Item__c;
            oppCompWrapper.OliProductName = (op.Opportunity_Line_Item__r != null && op.Opportunity_Line_Item__r.Product2 != null)
                ? op.Opportunity_Line_Item__r.Product2.Name : '';
            oppCompWrapper.PGPItemNo = op.PGP_Item_No__c;
            oppCompWrapper.Packaging = op.Packaging__c;
            oppCompWrapper.MaterialNo = op.Material_No__c;
            oppCompWrapper.GlassWeight = op.Glass_Weight__c;
            oppCompWrapper.TypeOfGlass = op.Type_of_Glass__c;
            oppCompWrapper.Decoration = op.Decoration__c;
            oppCompWrapper.PortOfArrival = op.Port_of_Arrival__c;
            oppCompWrapper.ValueOfBusiness = op.Value_of_Business__c;
            oppCompWrapper.GlassPlant = op.Glass_Plant__c;
            oppCompWrapper.SpecialityInfo = op.Speciality_Information__c;
            oppCompWrapper.NoOfFurnance = op.No_of_Furnance__c;
            oppCompWrapper.OverallTons = op.Overall_Tons__c;
            oppCompWrapper.TargetPrice = op.Target_Price__c;
            oppCompWrapper.CompetitorCountry = op.Competitor_Country__c;
            oppCompWrapper.IncoTerms = op.Inco_Terms__c;
            oppCompWrapper.SourceOfInformation = op.Source_of_Information__c;
            oppCompWrapper.AnnualVolume = op.Annual_Volume__c;
            oppCompWrapper.EndCustomer = op.End_Customer__c;
            oppCompetotorWrapperList.add(oppCompWrapper);
        }
        return oppCompetotorWrapperList;

    }

    @AuraEnabled
    public static Boolean createOpportunityCompetitor(String opportunityCompetitors) {
       List<OpportunityCompetitorWrapper> opportunityCompetitorWrapperList = (List<OpportunityCompetitorWrapper>) JSON.deserialize(opportunityCompetitors, List<OpportunityCompetitorWrapper>.class);
        List<Opportunity_Competitor__c> opportunityCompetitorsToInsert = new List<Opportunity_Competitor__c>();
         Opportunity_Competitor__c updateExistingOppCompetitor = new  Opportunity_Competitor__c();
        List<Opportunity_Competitor__c> existingLostToOppCompetitor = [SELECT Id,Name,Lost_to__c ,Opportunity__c FROM Opportunity_Competitor__c where Opportunity__c =: opportunityCompetitorWrapperList[0].OpportunityId and Lost_to__c=true];
        Boolean isExistingOppCompetitor = false;
        // PGP Product = the selected line item's product
        Set<Id> oliIds = new Set<Id>();
        for (OpportunityCompetitorWrapper w : opportunityCompetitorWrapperList) {
            if (String.isNotBlank(w.OliId)) oliIds.add(Id.valueOf(w.OliId));
        }
        Map<Id, OpportunityLineItem> oliById = new Map<Id, OpportunityLineItem>(
            [SELECT Id, Product2Id FROM OpportunityLineItem WHERE Id IN :oliIds]);
        for(OpportunityCompetitorWrapper wrapper : opportunityCompetitorWrapperList){
                Opportunity_Competitor__c oppCompetitor = new  Opportunity_Competitor__c();
                if(existingLostToOppCompetitor.size()>0 && wrapper.OppCompetitorId== existingLostToOppCompetitor[0].Id &&
                existingLostToOppCompetitor[0].Lost_to__c != wrapper.LostTo){
                    existingLostToOppCompetitor[0].Lost_to__c = false;
                    isExistingOppCompetitor=true;
                }
                if(wrapper.OppCompetitorId != null){
                    oppCompetitor.Id = wrapper.OppCompetitorId;
                }
                // OpportunityId carries the parent record the screen was opened from: Opportunity, Lead or Account
                Id parentId = String.isNotBlank(wrapper.OpportunityId) ? Id.valueOf(wrapper.OpportunityId) : null;
                Schema.SObjectType parentType = parentId != null ? parentId.getSObjectType() : null;
                if (parentType == Lead.SObjectType) {
                    oppCompetitor.Lead__c = parentId;
                } else if (parentType == Account.SObjectType) {
                    oppCompetitor.Account__c = parentId;
                } else {
                    oppCompetitor.Opportunity__c = parentId;
                }
                oppCompetitor.Competitor__c = wrapper.CompetitorId !=null ? wrapper.CompetitorId :'';
                oppCompetitor.Name = wrapper.Name;
                oppCompetitor.Country_of_Bottle_Origin__c = wrapper.OriginCountry;
                oppCompetitor.Competitor_Product__c = wrapper.Product;
                oppCompetitor.Competitor_bottle_price__c = wrapper.Price;
                oppCompetitor.Lost_to__c = wrapper.LostTo;
                oppCompetitor.Additional_Comments__c = wrapper.AdditionalComments;
                if (String.isNotBlank(wrapper.OliId)) {
                    oppCompetitor.Opportunity_Line_Item__c = Id.valueOf(wrapper.OliId);
                    OpportunityLineItem oli = oliById.get(oppCompetitor.Opportunity_Line_Item__c);
                    if (oli != null) oppCompetitor.PGP_Product_Name__c = oli.Product2Id;
                }
                oppCompetitor.PGP_Item_No__c = wrapper.PGPItemNo;
                oppCompetitor.Packaging__c = wrapper.Packaging;
                oppCompetitor.Material_No__c = wrapper.MaterialNo;
                oppCompetitor.Glass_Weight__c = wrapper.GlassWeight;
                oppCompetitor.Type_of_Glass__c = wrapper.TypeOfGlass;
                oppCompetitor.Decoration__c = wrapper.Decoration;
                oppCompetitor.Port_of_Arrival__c = wrapper.PortOfArrival;
                oppCompetitor.Value_of_Business__c = wrapper.ValueOfBusiness;
                oppCompetitor.Glass_Plant__c = wrapper.GlassPlant;
                oppCompetitor.Speciality_Information__c = wrapper.SpecialityInfo;
                oppCompetitor.No_of_Furnance__c = wrapper.NoOfFurnance;
                oppCompetitor.Overall_Tons__c = wrapper.OverallTons;
                oppCompetitor.Target_Price__c = wrapper.TargetPrice;
                oppCompetitor.Competitor_Country__c = wrapper.CompetitorCountry;
                oppCompetitor.Inco_Terms__c = wrapper.IncoTerms;
                oppCompetitor.Source_of_Information__c = wrapper.SourceOfInformation;
                oppCompetitor.Annual_Volume__c = wrapper.AnnualVolume;
                oppCompetitor.End_Customer__c = wrapper.EndCustomer;
                opportunityCompetitorsToInsert.add(oppCompetitor);
        }
        appendCountriesToCompetitors(opportunityCompetitorWrapperList);

        if(isExistingOppCompetitor && !existingLostToOppCompetitor.isEmpty()){
            update existingLostToOppCompetitor;
        }
        if(!opportunityCompetitorsToInsert.isEmpty()){
            Database.upsert(opportunityCompetitorsToInsert);
        }
        return true;

    }

    // Countries picked on the screen that the competitor master doesn't list yet are appended to
    // Competitor__c.Competitor_Countries__c, so they show in the dropdown next time.
    private static void appendCountriesToCompetitors(List<OpportunityCompetitorWrapper> wrappers) {
        Map<String, String> codeByLabel = new Map<String, String>();
        for (Schema.PicklistEntry e : Competitor__c.Competitor_Countries__c.getDescribe().getPicklistValues()) {
            codeByLabel.put(e.getLabel(), e.getValue());
        }
        Map<Id, Set<String>> pickedByComp = new Map<Id, Set<String>>();
        for (OpportunityCompetitorWrapper w : wrappers) {
            String code = codeByLabel.get(w.CompetitorCountry);
            if (code == null || String.isBlank(w.CompetitorId)) continue;
            Id compId = Id.valueOf(w.CompetitorId);
            if (!pickedByComp.containsKey(compId)) pickedByComp.put(compId, new Set<String>());
            pickedByComp.get(compId).add(code);
        }
        if (pickedByComp.isEmpty()) return;
        List<Competitor__c> toUpdate = new List<Competitor__c>();
        for (Competitor__c c : [SELECT Id, Competitor_Countries__c FROM Competitor__c WHERE Id IN :pickedByComp.keySet()]) {
            Set<String> codes = new Set<String>();
            if (String.isNotBlank(c.Competitor_Countries__c)) codes.addAll(c.Competitor_Countries__c.split(';'));
            Integer before = codes.size();
            codes.addAll(pickedByComp.get(c.Id));
            if (codes.size() > before) {
                c.Competitor_Countries__c = String.join(new List<String>(codes), ';');
                toUpdate.add(c);
            }
        }
        if (!toUpdate.isEmpty()) update toUpdate;
    }

    public class OpportunityCompetitorWrapper{
        @AuraEnabled
        public String OppCompetitorId;
        @AuraEnabled
        public String OpportunityId;
        @AuraEnabled
        public String CompetitorId;
        @AuraEnabled
        public String Name;
        @AuraEnabled
        public String OriginCountry;
        @AuraEnabled
        public String Product;
        @AuraEnabled
        public Decimal Price;
        @AuraEnabled
        public Boolean LostTo;
        @AuraEnabled
        public String AdditionalComments;
        @AuraEnabled
        public String OliId;
        @AuraEnabled
        public String OliProductName;
        @AuraEnabled
        public String PGPItemNo;
        @AuraEnabled
        public String Packaging;
        @AuraEnabled
        public String MaterialNo;
        @AuraEnabled
        public String GlassWeight;
        @AuraEnabled
        public String TypeOfGlass;
        @AuraEnabled
        public String Decoration;
        @AuraEnabled
        public String PortOfArrival;
        @AuraEnabled
        public String ValueOfBusiness;
        @AuraEnabled
        public String GlassPlant;
        @AuraEnabled
        public String SpecialityInfo;
        @AuraEnabled
        public Decimal NoOfFurnance;
        @AuraEnabled
        public Decimal OverallTons;
        @AuraEnabled
        public Decimal TargetPrice;
        @AuraEnabled
        public String CompetitorCountry;
        @AuraEnabled
        public String IncoTerms;
        @AuraEnabled
        public String SourceOfInformation;
        @AuraEnabled
        public Decimal AnnualVolume;
        @AuraEnabled
        public String EndCustomer;
    }

    @AuraEnabled
    public static List<OLICompetitorWrapper> getOpportunityLineItems(String oppId) {
        List<OpportunityLineItem> olis = [
            SELECT Id, Product2.Name, Product2.ProductCode, Product2.MRN_No__c,
                   Quantity, Weight__c, Current_Supplier__c, Current_Supplier__r.Name
            FROM OpportunityLineItem
            WHERE OpportunityId = :oppId
        ];
        List<OLICompetitorWrapper> wrappers = new List<OLICompetitorWrapper>();
        for (OpportunityLineItem oli : olis) {
            OLICompetitorWrapper w = new OLICompetitorWrapper();
            w.oliId = oli.Id;
            w.productName = oli.Product2 != null ? oli.Product2.Name : '';
            w.quantity = oli.Quantity;
            w.weight = oli.Weight__c;
            w.currentSupplierId = oli.Current_Supplier__c != null ? String.valueOf(oli.Current_Supplier__c) : '';
            w.currentSupplierName = oli.Current_Supplier__r != null ? oli.Current_Supplier__r.Name : '';
            w.pgpItemNo = oli.Product2 != null ? oli.Product2.ProductCode : '';
            w.materialNo = oli.Product2 != null ? oli.Product2.MRN_No__c : '';
            wrappers.add(w);
        }
        return wrappers;
    }

    @AuraEnabled
    public static Boolean saveProductCompetitors(String assignments) {
        List<OLICompetitorWrapper> wrappers = (List<OLICompetitorWrapper>) JSON.deserialize(assignments, List<OLICompetitorWrapper>.class);
        List<OpportunityLineItem> toUpdate = new List<OpportunityLineItem>();
        for (OLICompetitorWrapper w : wrappers) {
            if (w.oliId != null) {
                OpportunityLineItem oli = new OpportunityLineItem(Id = w.oliId);
                oli.Current_Supplier__c = String.isNotBlank(w.currentSupplierId) ? Id.valueOf(w.currentSupplierId) : null;
                toUpdate.add(oli);
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
        return true;
    }

    public class OLICompetitorWrapper {
        @AuraEnabled public String oliId;
        @AuraEnabled public String productName;
        @AuraEnabled public Decimal quantity;
        @AuraEnabled public Decimal weight;
        @AuraEnabled public String currentSupplierId;
        @AuraEnabled public String currentSupplierName;
        @AuraEnabled public String pgpItemNo;
        @AuraEnabled public String materialNo;
    }

    @AuraEnabled(cacheable=true)
    public static List<String> getCountryPicklistValues() {

        List<String> countryValues = new List<String>();

        Schema.DescribeFieldResult fieldResult = Schema.Competitor__c.Competitor_Country__c.getDescribe();
        List<Schema.PicklistEntry> picklistEntries = fieldResult.getPicklistValues();

        for (Schema.PicklistEntry entry : picklistEntries) {
            countryValues.add(entry.getLabel());
        }

        return countryValues;
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getIncoTermsOptions() {
        List<Map<String, String>> options = new List<Map<String, String>>();
        for (Schema.PicklistEntry entry : Opportunity_Competitor__c.Inco_Terms__c.getDescribe().getPicklistValues()) {
            options.add(new Map<String, String>{ 'label' => entry.getLabel(), 'value' => entry.getValue() });
        }
        return options;
    }
}