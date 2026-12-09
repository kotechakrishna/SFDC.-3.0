public class QuoteTemplateControllerUS {
    public Id recordId { get; set; }
    
    public TermsWrapper terms { get; set; }
    public class TermsWrapper {
        @AuraEnabled public String heading { get; set; }
        @AuraEnabled public String body { get; set; }
    }
    
    // Wrapper class to hold quote data
    public class QuoteWrapper {
        public String customerNumber { get; set; }
        public String customerName { get; set; }
        public String quotationDate { get; set; }
        public String quotationNumber { get; set; }
        
        public String customerContact { get; set; }
        public String partDescription { get; set; }
        public String plantOfManufacturing { get; set; }
        public String projectNumber { get; set; }
        
        public String drawingNumber { get; set; }
        public String material { get; set; }
        public String glassType { get; set; }
        public String marketSegment { get; set; }
        public String salesRepresentative { get; set; }
        
        public String priorQuotation { get; set; }
        public String customerServiceFax { get; set; }
        public String pds { get; set; }
        public String externalTreat { get; set; }
        public String internalTreat { get; set; }
        public String firePolish { get; set; }
        public String neckFinish { get; set; }
        public String wtgms { get; set; }
        public String wtozs { get; set; }
        public String decoProcess { get; set; }
        public String ConditionType { get; set; }
        
        
        public String customerAddress { get; set; }
        public String DeliveryCompanyName { get; set; }
        public String DeliveryCompanyAddress { get; set; }
        public String GlassColour { get; set; }
        
        public List<PriceData> productionRunPrices { get; set; }
        public List<PriceData> decoMoqPrices { get; set; }
        public String pallets { get; set; }
        public String palletCharges { get; set; }
        public String packaging { get; set; }
        public String moldParticipation { get; set; }
        public String unitToolPricing { get; set; }
        public String totalMoldCost { get; set; }
        public String annualQuantity { get; set; }
        public String paymentTerms { get; set; }
        public String freight { get; set; }
        public String incoterm { get; set; }
        public String remarks { get; set; }
        public String sort1 { get; set; }
        public String storage { get; set; }
        public String leadSampling { get; set; }
        public String leadtooling { get; set; }
        public String leadProduction { get; set; }
        public String stdLeadTime { get; set; }
        public String currencyType { get; set; }
        public String termsAndConditions { get; set; }
        public String address { get; set; }
        public String unitToolIncPricing { get; set; }
        public String unitToolPricingIncSampling { get; set; }  
        public String productionMoldPricing { get; set; }
        public String PGPAddress { get; set; }
        
        public Boolean showGlassPrice { get; set; }
        public Boolean showFlexoPackaging { get; set; }
        public Boolean showScreendPrice { get; set; }
        
        public Boolean showAcidFrostedPrice { get; set; }
        public Boolean showSprayedPrice { get; set; }
        public Boolean showHotFoilPrice { get; set; }
        public Boolean showTwoPassScreenedPrice { get; set; }
        public Boolean showMatalization { get; set; }
        public Boolean showLableFixing { get; set; }
        public Boolean showTotal { get; set; }
        
        public Boolean showFreight {get; set;}
        public Boolean showRemarks {get; set;}
        public Boolean showTermsAndConditions {get; set;}
        public Boolean showDecoMoq { get; set; }
        public Boolean showMoldParticipation { get; set; }

    }
    
    // Wrapper for price data
    public class PriceData {
        public String runSize { get; set; }
        public String glassPrice { get; set; }
        public String flexoPackaging { get; set; }
        public String screendPrice { get; set; }
        public String acidFrostedPrice { get; set; }
        public String sprayedPrice { get; set; }
        public String hotFoilPrice { get; set; }
        public String twoPassScreenedPrice { get; set; }
        public String matalization { get; set; }
        public String lablefixing { get; set; }
        public String total { get; set; }
    } 
    
    public QuoteWrapper quoteData { get; set; }
    
    public QuoteTemplateControllerUS(ApexPages.StandardController ctlr){
        this.recordId = ctlr.getId();
        if(recordId != null){
            loadQuoteData(); 
        }
    }
    
    public void loadQuoteData() {
        
        terms = getTermsAndConditions();
        
        quoteData = new QuoteWrapper();

        Quote qt =  [Select Id, AccountId, Account.Name,Account.Fax,Account.AccountNumber,Account.Phone,Account.Accout_Status__c, 
                     Account.Address_Line_1__c,Account.Address_Line_2__c,Account.Address_Line_3__c,Account.City__c,Account.Zip_Postal_Code__c,
                     toLabel(Opportunity.LoB__c), Packaging__c,Prior_Quote__c, Prior_Quote__r.QuoteNumber,PGP_Address__c,
                     PRODUCTION_MOLD_PRICING__c,TOTAL_MOLD_COST__c,LeadTime__c,CreatedById,QuoteNumber,Project_Number__c,
                     Contact.Name, Contact.Account.Name,Storage_Charges__c,
                     
                     MOQ1__c,MOQ2__c,MOQ3__c,MOQ4__c,MOQ5__c,MOQ6__c,MOQ7__c,MOQ8__c,MOQ9__c,
                     GLASS_PRICE_MOQ1__c,GLASS_PRICE_MOQ2__c,GLASS_PRICE_MOQ3__c,GLASS_PRICE_MOQ4__c,GLASS_PRICE_MOQ5__c,GLASS_PRICE_MOQ6__c,GLASS_PRICE_MOQ7__c,GLASS_PRICE_MOQ8__c,GLASS_PRICE_MOQ9__c,
                     FLEXO_PACKAGING_MOQ1__c,FLEXO_PACKAGING_MOQ2__c,FLEXO_PACKAGING_MOQ3__c,FLEXO_PACKAGING_MOQ4__c,FLEXO_PACKAGING_MOQ5__c,FLEXO_PACKAGING_MOQ6__c,FLEXO_PACKAGING_MOQ7__c,FLEXO_PACKAGING_MOQ8__c,FLEXO_PACKAGING_MOQ9__c,
                     SCREENED_PRICE_MOQ_1__c,SCREENED_PRICE_MOQ_2__c,SCREENED_PRICE_MOQ_3__c,SCREENED_PRICE_MOQ_4__c,SCREENED_PRICE_MOQ_5__c,SCREENED_PRICE_MOQ_6__c,SCREENED_PRICE_MOQ_7__c,SCREENED_PRICE_MOQ_8__c,SCREENED_PRICE_MOQ_9__c,
                     TOTAL_PRICE_PER_MOQ_1__c,TOTAL_PRICE_PER_MOQ_2__c,TOTAL_PRICE_PER_MOQ_3__c,TOTAL_PRICE_PER_MOQ_4__c,TOTAL_PRICE_PER_MOQ_5__c,TOTAL_PRICE_PER_MOQ_6__c,TOTAL_PRICE_PER_MOQ_7__c,TOTAL_PRICE_PER_MOQ_8__c,TOTAL_PRICE_PER_MOQ_9__c,
                     DECOMOQ1__c,DECOMOQ2__c,DECOMOQ3__c,DECOMOQ4__c,DECOMOQ5__c,DECOMOQ6__c,DECOMOQ7__c,DECOMOQ8__c,DECOMOQ9__c,
                     ACID_FROST_PRICE_MOQ_1__c,ACID_FROST_PRICE_MOQ_2__c,ACID_FROST_PRICE_MOQ_3__c,ACID_FROST_PRICE_MOQ_4__c,ACID_FROST_PRICE_MOQ_5__c,ACID_FROST_PRICE_MOQ_6__c,ACID_FROST_PRICE_MOQ_7__c,ACID_FROST_PRICE_MOQ_8__c,ACID_FROST_PRICE_MOQ_9__c,
                     SPRAYED_PRICE_MOQ_1__c,SPRAYED_PRICE_MOQ_2__c,SPRAYED_PRICE_MOQ_3__c,SPRAYED_PRICE_MOQ_4__c,SPRAYED_PRICE_MOQ_5__c,SPRAYED_PRICE_MOQ_6__c,SPRAYED_PRICE_MOQ_7__c,SPRAYED_PRICE_MOQ_8__c,SPRAYED_PRICE_MOQ_9__c,
                     HOT_FOIL_PRICE_MOQ_1__c,HOT_FOIL_PRICE_MOQ_2__c,HOT_FOIL_PRICE_MOQ_3__c,HOT_FOIL_PRICE_MOQ_4__c,HOT_FOIL_PRICE_MOQ_5__c,HOT_FOIL_PRICE_MOQ_6__c,HOT_FOIL_PRICE_MOQ_7__c,HOT_FOIL_PRICE_MOQ_8__c,HOT_FOIL_PRICE_MOQ_9__c,
                     TWO_PASS_SCREENED_PRICE_MOQ_1__c,TWO_PASS_SCREENED_PRICE_MOQ_2__c,TWO_PASS_SCREENED_PRICE_MOQ_3__c,TWO_PASS_SCREENED_PRICE_MOQ_4__c,TWO_PASS_SCREENED_PRICE_MOQ_5__c,TWO_PASS_SCREENED_PRICE_MOQ_6__c,TWO_PASS_SCREENED_PRICE_MOQ_7__c,TWO_PASS_SCREENED_PRICE_MOQ_8__c,TWO_PASS_SCREENED_PRICE_MOQ_9__c,
                     METALIZATION_MOQ_1__c,METALIZATION_MOQ_2__c,METALIZATION_MOQ_3__c,METALIZATION_MOQ_4__c,METALIZATION_MOQ_5__c,METALIZATION_MOQ_6__c,METALIZATION_MOQ_7__c,METALIZATION_MOQ_8__c,METALIZATION_MOQ_9__c,
                     LABLE_FIXING_MOQ_1__c,LABLE_FIXING_MOQ_2__c,LABLE_FIXING_MOQ_3__c,LABLE_FIXING_MOQ_4__c,LABLE_FIXING_MOQ_5__c,LABLE_FIXING_MOQ_6__c,LABLE_FIXING_MOQ_7__c,LABLE_FIXING_MOQ_8__c,LABLE_FIXING_MOQ_9__c,
                     
                     External_Treat__c,Internal_Treat__c,Fire_Polish__c,Pallet_Charges__c,Condition_Type__c,
                     UNIT_TOOL_PRICING_INC_SAMPLING__c,Lead_Time_sampling__c,LeadTime_Commercial_tooling__c, LeadTime_Production__c,ContactId, toLabel(Payment_Terms__c), toLabel(Inco_Term__c), CurrencyIsoCode, 
                     ANNUAL_QTY__c, CreatedBy.Name
                     ,REMARKS__c,PDI__c,FREIGHT__c,Terms_and_Conditions__c,
                     Ship_To_Party__c, Ship_To_Party__r.Name, Address_Line_1_Ship_to_Party__c, Address_Line_2_Ship_to_Party__c, Address_Line_3_Ship_to_Party__c, 
                     Country_Ship_to_Party__c, Region_Ship_to_Party__c, Zip_Postal_Code_Ship_to_Party__c,Bill_To_Party__c,Bill_To_Party__r.Name,Address_Line_1_Bill_to_Party__c,Address_Line_2_Bill_to_Party__c,Address_Line_3_Bill_to_Party__c,
                     Country_Bill_to_Party__c,Region_Bill_to_Party__c,Zip_Postal_Code_Bill_to_Party__c,Account_Name__c,
                     (SELECT Id, toLabel(Plant__c), Product_NeckFinish__c, Pallet_Type__c,toLabel(Sort__c), Description,Additional_Remarks_Charges__c, Product2Id 
                      FROM QuoteLineItems ORDER By CreatedDate DESC) 
                     from Quote Where Id =:this.recordId Order By CreatedDate DESC LIMIT 1];
        
        
        Product2 product = [Select Id,Material_Category__c,ProductCode, toLabel(Glass_Colour__c),toLabel(Stock_Type__c), toLabel(Material_Group__c),toLabel(Material_Group_3__c), toLabel(Glass_Type__c), StockKeepingUnit, Weight__c,weight_ozs__c, (Select Id, Material__c from Order_Line_Items__r) from Product2 Where Id =:qt.QuoteLineItems[0].Product2Id];
        
        //PGP ADDRESS FROM METAData
        String countryCode = String.valueOf(qt.PGP_Address__c);
        
        if (String.isNotBlank(countryCode)) {
            countryCode = countryCode.trim().toUpperCase().replace(' ', '_');
            List<PGP_Address__mdt> metaList = [SELECT Address__c FROM PGP_Address__mdt WHERE DeveloperName = :('PGP_' + countryCode + '_ADDRESS' ) LIMIT 1];
            if (!metaList.isEmpty()) { quoteData.PGPAddress = metaList[0].Address__c;}
        }
        
        quoteData.customerNumber = qt.Account.Accout_Status__c == 'Active' ? qt.Account.AccountNumber : 'Prospect';
        quoteData.customerName = qt.Account.Name;
        quoteData.currencyType = qt.CurrencyIsoCode;
        quoteData.quotationDate = String.valueOf(System.now().Date());
        
        quoteData.quotationNumber = qt.QuoteNumber;
        quoteData.customerContact = qt.ContactId != null ? qt.Contact.Name : '';//qt.Account.Phone != null ? String.valueOf(qt.Account.Phone) : String.valueOf(qt.Account.Mobile__c);
        quoteData.partDescription = qt.QuoteLineItems.size() > 0 ? qt.QuoteLineItems[0].Description : null;
        quoteData.plantOfManufacturing = qt.QuoteLineItems.size() > 0 ? qt.QuoteLineItems[0].Plant__c: null;
        
        quoteData.projectNumber = (qt.Project_Number__c != null && qt.Project_Number__c != '') ? qt.Project_Number__c : 'NA';
        if (!String.isBlank(product.ProductCode) && product.ProductCode.length() >= 11) {
            quoteData.drawingNumber = product.ProductCode.substring(2, 11);
        } else {
            quoteData.drawingNumber = '';
        }
        quoteData.material = product.Material_Category__c;
        quoteData.glassType = product.Glass_Type__c;
        quoteData.marketSegment = qt.Opportunity.LoB__c; 
        
        quoteData.salesRepresentative = qt.CreatedBy.Name;
        quoteData.priorQuotation = qt.Prior_Quote__c != null ? qt.Prior_Quote__r.QuoteNumber : 'NA';
        quoteData.customerServiceFax = qt.Account.Fax != null ? String.valueOf(qt.Account.Fax) : String.valueOf(qt.Account.Phone);
        quoteData.pds = qt.PDI__c;
        
        quoteData.externalTreat = qt.External_Treat__c != null ? qt.External_Treat__c : 'NA';
        quoteData.internalTreat = qt.Internal_Treat__c != null ? qt.Internal_Treat__c : 'NA';
        quoteData.firePolish = qt.Fire_Polish__c != null ? qt.Fire_Polish__c : 'NA';
        quoteData.wtgms = product.Weight__c != NULL ? String.valueOf(product.Weight__c) : 'NA';
        quoteData.wtozs = product.weight_ozs__c != null ? String.valueOf(product.weight_ozs__c) : 'NA';
        quoteData.neckFinish = qt.QuoteLineItems.size() > 0 ? qt.QuoteLineItems[0].Product_NeckFinish__c : null;
        quoteData.decoProcess = product.Material_Group_3__c;
        quoteData.sort1 = qt.QuoteLineItems.size() > 0 ? qt.QuoteLineItems[0].sort__c : 'NA';
        // Convert multipicklist to string with "+" separator
        if (qt.Condition_Type__c != null) {
            quoteData.ConditionType = String.join(
                qt.Condition_Type__c.split(';'),
                ' + '
            );
        } else {
            quoteData.ConditionType = 'NA';
        }
        
        // Create a list to hold the parts of the address BillToPary
        List<String> billtoaddressParts = new List<String>();
        
        // Add each part to the list only if it is not blank
        if (String.isNotBlank(qt.Bill_To_Party__r.Name)) { billtoaddressParts.add(qt.Bill_To_Party__r.Name + '<br/>');
        }
        if (String.isNotBlank(qt.Address_Line_1_Bill_to_Party__c)) { billtoaddressParts.add(qt.Address_Line_1_Bill_to_Party__c);
        }
        if (String.isNotBlank(qt.Address_Line_2_Bill_to_Party__c)) { billtoaddressParts.add(qt.Address_Line_2_Bill_to_Party__c);
        }
        if (String.isNotBlank(qt.Address_Line_3_Bill_to_Party__c)) { billtoaddressParts.add(qt.Address_Line_3_Bill_to_Party__c);
        }
        if (String.isNotBlank(qt.Country_Bill_to_Party__c)) { billtoaddressParts.add(qt.Country_Bill_to_Party__c);
        }
        if (String.isNotBlank(qt.Region_Bill_to_Party__c)) { billtoaddressParts.add(qt.Region_Bill_to_Party__c);
        }
        if (String.isNotBlank(qt.Zip_Postal_Code_Bill_to_Party__c)) { billtoaddressParts.add(qt.Zip_Postal_Code_Bill_to_Party__c);
        }
        
        /* Join the list elements into a single string, separated by spaces
        quoteData.DeliveryCompanyAddress = String.join(addressParts, ' '); */
        
        
        // Join the list elements into a single string, separated by spaces
        quoteData.customerAddress = String.join(billtoaddressParts,' ');
        
        // Create a list to hold the parts of the address ShipToParty
        List<String> addressParts = new List<String>();
        
        // Add each part to the list only if it is not blank
        if (String.isNotBlank(qt.Ship_To_Party__r.Name)) { addressParts.add(qt.Ship_To_Party__r.Name + '<br/>');
        }
        if (String.isNotBlank(qt.Address_Line_1_Ship_to_Party__c)) { addressParts.add(qt.Address_Line_1_Ship_to_Party__c);
        }
        if (String.isNotBlank(qt.Address_Line_2_Ship_to_Party__c)) { addressParts.add(qt.Address_Line_2_Ship_to_Party__c);
        }
        if (String.isNotBlank(qt.Address_Line_3_Ship_to_Party__c)) { addressParts.add(qt.Address_Line_3_Ship_to_Party__c);
        }
        if (String.isNotBlank(qt.Country_Ship_to_Party__c)) { addressParts.add(qt.Country_Ship_to_Party__c);
        }
        if (String.isNotBlank(qt.Region_Ship_to_Party__c)) { addressParts.add(qt.Region_Ship_to_Party__c);
        }
        if (String.isNotBlank(qt.Zip_Postal_Code_Ship_to_Party__c)) { addressParts.add(qt.Zip_Postal_Code_Ship_to_Party__c);
        }
        
        // Join the list elements into a single string, separated by spaces
        quoteData.DeliveryCompanyAddress = String.join(addressParts, ' ');
        
        //quoteData.CustomerContactName = (conList != null && !conList.isEmpty()) ? conList[0].Name : null;
        quoteData.DeliveryCompanyName = qt.Ship_To_Party__r != null ? qt.Ship_To_Party__r.Name : '';
        quoteData.GlassColour = product.Glass_Colour__c != null ? product.Glass_Colour__c : 'NA';
        
        quoteData.unitToolPricingIncSampling = String.valueOf(qt.UNIT_TOOL_PRICING_INC_SAMPLING__c);
        

        quoteData.productionRunPrices = new List<PriceData>();
        quoteData.showGlassPrice = false;
        quoteData.showFlexoPackaging = false;
        quoteData.showScreendPrice = false;
        quoteData.showTotal = false;
        
        addRunSizeIfPresent(qt.MOQ1__c, qt.GLASS_PRICE_MOQ1__c, qt.FLEXO_PACKAGING_MOQ1__c, qt.SCREENED_PRICE_MOQ_1__c,qt.TOTAL_PRICE_PER_MOQ_1__c);
        addRunSizeIfPresent(qt.MOQ2__c, qt.GLASS_PRICE_MOQ2__c, qt.FLEXO_PACKAGING_MOQ2__c, qt.SCREENED_PRICE_MOQ_2__c,qt.TOTAL_PRICE_PER_MOQ_2__c);
        addRunSizeIfPresent(qt.MOQ3__c, qt.GLASS_PRICE_MOQ3__c, qt.FLEXO_PACKAGING_MOQ3__c, qt.SCREENED_PRICE_MOQ_3__c,qt.TOTAL_PRICE_PER_MOQ_3__c);
        addRunSizeIfPresent(qt.MOQ4__c, qt.GLASS_PRICE_MOQ4__c, qt.FLEXO_PACKAGING_MOQ4__c, qt.SCREENED_PRICE_MOQ_4__c,qt.TOTAL_PRICE_PER_MOQ_4__c);
        addRunSizeIfPresent(qt.MOQ5__c, qt.GLASS_PRICE_MOQ5__c, qt.FLEXO_PACKAGING_MOQ5__c, qt.SCREENED_PRICE_MOQ_5__c,qt.TOTAL_PRICE_PER_MOQ_5__c);
        addRunSizeIfPresent(qt.MOQ6__c, qt.GLASS_PRICE_MOQ6__c, qt.FLEXO_PACKAGING_MOQ6__c, qt.SCREENED_PRICE_MOQ_6__c,qt.TOTAL_PRICE_PER_MOQ_6__c);
        addRunSizeIfPresent(qt.MOQ7__c, qt.GLASS_PRICE_MOQ7__c, qt.FLEXO_PACKAGING_MOQ7__c, qt.SCREENED_PRICE_MOQ_7__c,qt.TOTAL_PRICE_PER_MOQ_7__c);
        addRunSizeIfPresent(qt.MOQ8__c, qt.GLASS_PRICE_MOQ8__c, qt.FLEXO_PACKAGING_MOQ8__c, qt.SCREENED_PRICE_MOQ_8__c,qt.TOTAL_PRICE_PER_MOQ_8__c);
        addRunSizeIfPresent(qt.MOQ9__c, qt.GLASS_PRICE_MOQ9__c, qt.FLEXO_PACKAGING_MOQ9__c, qt.SCREENED_PRICE_MOQ_9__c,qt.TOTAL_PRICE_PER_MOQ_9__c);
        
        quoteData.decoMoqPrices = new List<PriceData>();
        quoteData.showAcidFrostedPrice = false;
        quoteData.showSprayedPrice = false;
        quoteData.showHotFoilPrice = false;
        quoteData.showTwoPassScreenedPrice = false;
        quoteData.showMatalization = false;
        quoteData.showLableFixing = false;
        //quoteData.showTotal = false;
        quoteData.showDecoMoq = false;
        //showDecoMoq
        
        addDecoRunSizeIfPresent(qt.DECOMOQ1__c, qt.ACID_FROST_PRICE_MOQ_1__c, qt.SPRAYED_PRICE_MOQ_1__c,
                                qt.HOT_FOIL_PRICE_MOQ_1__c, qt.TWO_PASS_SCREENED_PRICE_MOQ_1__c,
                                qt.METALIZATION_MOQ_1__c, qt.LABLE_FIXING_MOQ_1__c
                                );
        
        addDecoRunSizeIfPresent(qt.DECOMOQ2__c, qt.ACID_FROST_PRICE_MOQ_2__c, qt.SPRAYED_PRICE_MOQ_2__c,
                                qt.HOT_FOIL_PRICE_MOQ_2__c, qt.TWO_PASS_SCREENED_PRICE_MOQ_2__c,
                                qt.METALIZATION_MOQ_2__c, qt.LABLE_FIXING_MOQ_2__c
                                );
        
        addDecoRunSizeIfPresent(qt.DECOMOQ3__c, qt.ACID_FROST_PRICE_MOQ_3__c, qt.SPRAYED_PRICE_MOQ_3__c,
                                qt.HOT_FOIL_PRICE_MOQ_3__c, qt.TWO_PASS_SCREENED_PRICE_MOQ_3__c,
                                qt.METALIZATION_MOQ_3__c, qt.LABLE_FIXING_MOQ_3__c
                                );
        
        addDecoRunSizeIfPresent(qt.DECOMOQ4__c, qt.ACID_FROST_PRICE_MOQ_4__c, qt.SPRAYED_PRICE_MOQ_4__c,
                                qt.HOT_FOIL_PRICE_MOQ_4__c, qt.TWO_PASS_SCREENED_PRICE_MOQ_4__c,
                                qt.METALIZATION_MOQ_4__c, qt.LABLE_FIXING_MOQ_4__c
                                );
        
        addDecoRunSizeIfPresent(qt.DECOMOQ5__c, qt.ACID_FROST_PRICE_MOQ_5__c, qt.SPRAYED_PRICE_MOQ_5__c,
                                qt.HOT_FOIL_PRICE_MOQ_5__c, qt.TWO_PASS_SCREENED_PRICE_MOQ_5__c,
                                qt.METALIZATION_MOQ_5__c, qt.LABLE_FIXING_MOQ_5__c
                                );
        
        addDecoRunSizeIfPresent(qt.DECOMOQ6__c, qt.ACID_FROST_PRICE_MOQ_6__c, qt.SPRAYED_PRICE_MOQ_6__c,
                                qt.HOT_FOIL_PRICE_MOQ_6__c, qt.TWO_PASS_SCREENED_PRICE_MOQ_6__c,
                                qt.METALIZATION_MOQ_6__c, qt.LABLE_FIXING_MOQ_6__c
                                );
        
        addDecoRunSizeIfPresent(qt.DECOMOQ7__c, qt.ACID_FROST_PRICE_MOQ_7__c, qt.SPRAYED_PRICE_MOQ_7__c,
                                qt.HOT_FOIL_PRICE_MOQ_7__c, qt.TWO_PASS_SCREENED_PRICE_MOQ_7__c,
                                qt.METALIZATION_MOQ_7__c, qt.LABLE_FIXING_MOQ_7__c
                                );
        
        addDecoRunSizeIfPresent(qt.DECOMOQ8__c, qt.ACID_FROST_PRICE_MOQ_8__c, qt.SPRAYED_PRICE_MOQ_8__c,
                                qt.HOT_FOIL_PRICE_MOQ_8__c, qt.TWO_PASS_SCREENED_PRICE_MOQ_8__c,
                                qt.METALIZATION_MOQ_8__c, qt.LABLE_FIXING_MOQ_8__c
                                );
        
        addDecoRunSizeIfPresent(qt.DECOMOQ9__c, qt.ACID_FROST_PRICE_MOQ_9__c, qt.SPRAYED_PRICE_MOQ_9__c,
                                qt.HOT_FOIL_PRICE_MOQ_9__c, qt.TWO_PASS_SCREENED_PRICE_MOQ_9__c,
                                qt.METALIZATION_MOQ_9__c, qt.LABLE_FIXING_MOQ_9__c
                                );
        quoteData.showMoldParticipation = false;
        
        if ((qt.PRODUCTION_MOLD_PRICING__c != null && qt.PRODUCTION_MOLD_PRICING__c != 0) ||
            (qt.UNIT_TOOL_PRICING_INC_SAMPLING__c != null && qt.UNIT_TOOL_PRICING_INC_SAMPLING__c != 0) ||
            (qt.TOTAL_MOLD_COST__c != null && qt.TOTAL_MOLD_COST__c != 0) ) { quoteData.showMoldParticipation = true; }
        
        quoteData.pallets = qt.QuoteLineItems.size() > 0 ? qt.QuoteLineItems[0].Pallet_Type__c : null;
        quoteData.palletCharges = String.valueOf(qt.Pallet_Charges__c);//String.valueOf(qt.QuoteLineItems.size() > 0 ? qt.QuoteLineItems[0].Pallet_Charges__c : null);
        quoteData.packaging = qt.Packaging__c;
        quoteData.unitToolIncPricing = String.valueOf(qt.UNIT_TOOL_PRICING_INC_SAMPLING__c);
        quoteData.productionMoldPricing = String.valueOf(qt.PRODUCTION_MOLD_PRICING__c);
        quoteData.totalMoldCost = String.valueOf(qt.TOTAL_MOLD_COST__c);
        quoteData.freight = String.valueOf(qt.FREIGHT__c);
        quoteData.showFreight = String.valueOf(qt.FREIGHT__c) != null ? true : false;
        quoteData.annualQuantity = qt.ANNUAL_QTY__c;
        quoteData.paymentTerms = qt.Payment_Terms__c;
        quoteData.incoterm = qt.Inco_Term__c;
        quoteData.remarks = qt.REMARKS__c;
        quoteData.showRemarks = String.valueOf(qt.REMARKS__c) != null ? true : false;
        quoteData.storage = qt.Storage_Charges__c;
        quoteData.leadSampling = qt.Lead_Time_sampling__c;
        quoteData.leadtooling = qt.LeadTime_Commercial_tooling__c;
        quoteData.leadProduction = qt.LeadTime_Production__c;
        quoteData.stdLeadTime = qt.LeadTime__c;
        quoteData.termsAndConditions = qt.Terms_and_Conditions__c;
        quoteData.showTermsAndConditions = String.valueOf(qt.Terms_and_Conditions__c) != null ? true : false;
        }
    
    private void addRunSizeIfPresent(Decimal runSizeVal, Decimal glassPrice, Decimal flexoPackaging, Decimal screenedPrice, Decimal totalPrice) {
        if (runSizeVal != null && runSizeVal != 0) {
            PriceData pd = new PriceData();
            pd.runSize = String.valueOf(runSizeVal);
            pd.glassPrice = (glassPrice != null) ? String.valueOf(glassPrice) : null;
            pd.flexoPackaging = (flexoPackaging != null) ? String.valueOf(flexoPackaging) : null;
            pd.screendPrice = (screenedPrice != null) ? String.valueOf(screenedPrice) : null;
            pd.total = (totalPrice != null) ? String.valueOf(totalPrice) : null;
            
            quoteData.productionRunPrices.add(pd);
        }
        
        // Set visibility flags if any value exists
        if (glassPrice != null && glassPrice != 0) {
            quoteData.showGlassPrice = true;
        }
        if (flexoPackaging != null && flexoPackaging != 0) {
            quoteData.showFlexoPackaging = true;
        }
        if (screenedPrice != null && screenedPrice != 0) {
            quoteData.showScreendPrice = true;
        }
        if (totalPrice != null && totalPrice != 0) {
            quoteData.showTotal = true;
        }
    }
    
    private void addDecoRunSizeIfPresent(Decimal runSizeVal, Decimal acidFrostedPrice, Decimal sprayedPrice, Decimal hotFoilPrice, Decimal twoPassScreenedPrice, Decimal matalization, Decimal lableFixing) {
                                             
                                             if (runSizeVal != null && runSizeVal != 0) {
                                                 PriceData pd = new PriceData();
                                                 pd.runSize = String.valueOf(runSizeVal);
                                                 pd.acidFrostedPrice = (acidFrostedPrice != null) ? String.valueOf(acidFrostedPrice) : null;
                                                 pd.sprayedPrice = (sprayedPrice != null) ? String.valueOf(sprayedPrice) : null;
                                                 pd.hotFoilPrice = (hotFoilPrice != null) ? String.valueOf(hotFoilPrice) : null;
                                                 pd.twoPassScreenedPrice = (twoPassScreenedPrice != null) ? String.valueOf(twoPassScreenedPrice) : null;
                                                 pd.matalization = (matalization != null) ? String.valueOf(matalization) : null;
                                                 pd.lablefixing = (lableFixing != null) ? String.valueOf(lableFixing) : null;
                                                 //pd.total = (totalPrice != null) ? String.valueOf(totalPrice) : null;
                                                 
                                                 quoteData.decoMoqPrices.add(pd);
                                             }
                                               if (runSizeVal != null && runSizeVal != 0) {
                                                 quoteData.showDecoMoq = true;
                                             }
        
                                             
                                             if (acidFrostedPrice != null && acidFrostedPrice != 0) {
                                                 quoteData.showAcidFrostedPrice = true;
                                             }
                                             if (sprayedPrice != null && sprayedPrice != 0) {
                                                 quoteData.showSprayedPrice = true;
                                             }
                                             if (hotFoilPrice != null && hotFoilPrice != 0) {
                                                 quoteData.showHotFoilPrice = true;
                                             }
                                             if (twoPassScreenedPrice != null && twoPassScreenedPrice != 0) {
                                                 quoteData.showTwoPassScreenedPrice = true;
                                             }
                                             if (matalization != null && matalization != 0) {
                                                 quoteData.showMatalization = true;
                                             }
                                             if (lableFixing != null && lableFixing != 0) {
                                                 quoteData.showLableFixing = true;
                                             }
                                             
                                         }
    
    public static TermsWrapper getTermsAndConditions() {
        TermsWrapper wrapper = new TermsWrapper();
        
        PGP_Terms_and_Conditions_USA__mdt meta = [
            SELECT Heading__c, General_Terms_and_Conditions_US__c 
            FROM PGP_Terms_and_Conditions_USA__mdt 
            WHERE DeveloperName = 'General_Terms_and_Conditions_US' LIMIT 1
        ];
        
        wrapper.heading = meta.Heading__c;
        
        // Convert line breaks into <p> blocks
        String body = meta.General_Terms_and_Conditions_US__c;
        body = '<p>' + body.replaceAll('\\r?\\n', '</p><p>') + '</p>';
        
        wrapper.body = body;
        return wrapper;
    }
    
    public PageReference savePdfToQuoteDocument() {
        if(recordId == null){
            ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.ERROR,'Record Id is missing.'));
            return null;
        }
        
        // Enqueue the Queueable job
        System.enqueueJob(new QuotePDFGenerator(recordId,'US'));
        
        ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.CONFIRM,'PDF generation started. It will be attached shortly.'));
        return null;
    }
    
}