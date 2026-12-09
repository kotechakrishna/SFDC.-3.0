public class QuoteTemplateController {
    
    // The record Id of the Quote being viewed
    public Id recordId { get; set; }
    
    // Wrapper class to hold all Quote data for the VF page
    public class QuoteWrapper {
        public String customerNumber { get; set; }
        public String customerName { get; set; }
        public String quotationDate { get; set; }
        public String quotationNumber { get; set; }
        
        public String customerAddress { get; set; }
        public String DeliveryCompanyName { get; set; }
        public String DeliveryCompanyAddress { get; set; }
        public String GlassColour { get; set; }
        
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
        public List<PriceData> productionRunPrices { get; set; }
        public List<PriceData> decoMoqPrices { get; set; }
        public String otherCharges { get; set; }
        public String pallets { get; set; }
        public String palletCharges { get; set; }
        public String packaging { get; set; }
        public String moldParticipation { get; set; }
        public String unitToolPricing { get; set; }
        public String totalMoldCost { get; set; }
        public String annualQuantity { get; set; }
        public String paymentTerms { get; set; }
        public String incoterm { get; set; }
        public String remarks { get; set; }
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
        public String decoProcess { get; set; }
        public String otherCharges1 { get; set; }
        public String otherCharges2 { get; set; }
        public String otherCharges3 { get; set; }
        public String PGPAddress { get; set; }
        public String name { get; set; }
        
        // Boolean flags to control visibility of sections in VF page
        
        public Boolean showGlassPrice { get; set; }
        public Boolean showAcidFrostedPrice { get; set; }
        public Boolean showScreenedPrice { get; set; }
        public Boolean showSprayedPrice { get; set; }
        public Boolean showHotFoilPrice { get; set; }
        public Boolean showTwoPassScreenedPrice { get; set; }
        public Boolean showMatalization { get; set; }
        public Boolean showLableFixing { get; set; }
        public Boolean showOtherValueA { get; set; }
        public Boolean showOtherValueB { get; set; }
        public Boolean showOtherValueC { get; set; }
        public Boolean showTotal { get; set; }
        public Boolean showDecoMoq { get; set; }
        public Boolean showMoldParticipation { get; set; }
        
    }
    
    // Wrapper for price data
    public class PriceData {
        public String runSize { get; set; }
        public String total { get; set; }
        public String glassPrice { get; set; }
        public String acidFrostedPrice { get; set; }
        public String sprayedPrice { get; set; }
        public String hotFoilPrice { get; set; }
        public String twoPassScreenedPrice { get; set; }
        public String screenedPrice { get; set; }
        public String matalization { get; set; }
        public String lablefixing { get; set; }
        public String otherValueA { get; set; }
        public String otherValueB { get; set; }
        public String otherValueC { get; set; }
        public String DECOMOQ { get; set; }
    } 
    // Instance of QuoteWrapper used in VF page
    public QuoteWrapper quoteData { get; set; }
    
    // Constructor to initialize controller with StandardController
    public QuoteTemplateController(ApexPages.StandardController ctlr){
        this.recordId = ctlr.getId();
        if(recordId != null){
            loadQuoteData(); 
        }
    }
    
    // Main method to load quote details into wrapper
    public void loadQuoteData() {
        // Initialize the wrapper
        quoteData = new QuoteWrapper();
       
        // Fetch the Quote record and related details
        Quote qt = [Select Id, AccountId, Prior_Quote__c, Prior_Quote__r.QuoteNumber, Account.Name, Account.Accout_Status__c, Account.Fax,Account.AccountNumber,Account.Phone, toLabel(Opportunity.LoB__c), 
                    Account.Mobile__c,Account.Address_Line_1__c,Account.Address_Line_2__c,Account.Address_Line_3__c,Account.City__c,Account.Zip_Postal_Code__c,
                    Packaging__c, QuoteNumber,PGP_Address__c,
                    MOQ1__c,MOQ2__c,MOQ3__c,MOQ4__c,
                    GLASSPRICEMOQ1__c,GLASSPRICEMOQ2__c,GLASSPRICEMOQ3__c,GLASSPRICEMOQ4__c,
                    DECOMOQ1__c,DECOMOQ2__c,DECOMOQ3__c,DECOMOQ4__c,
                    ACID_FROSTED_PRICE_MOQ1__c,ACID_FROSTED_PRICE_MOQ2__c,ACID_FROSTED_PRICE_MOQ3__c,ACID_FROSTED_PRICE_MOQ4__c,
                    SCREENED_PRICE_MOQ1__c,SCREENED_PRICE_MOQ2__c,SCREENED_PRICE_MOQ3__c,SCREENED_PRICE_MOQ4__c,
                    SPRAYED_PRICE_MOQ1__c,SPRAYED_PRICE_MOQ2__c	,SPRAYED_PRICE_MOQ3__c,SPRAYED_PRICE_MOQ4__c,
                    HOT_FOIL_PRICE_MOQ1__c,HOT_FOIL_PRICE_MOQ2__c,HOT_FOIL_PRICE_MOQ3__c,HOT_FOIL_PRICE_MOQ4__c,
                    TWO_PASS_SCREENED_PRICE_MOQ1__c,TWO_PASS_SCREENED_PRICE_MOQ2__c,TWO_PASS_SCREENED_PRICE_MOQ3__c,TWO_PASS_SCREENED_PRICE_MOQ4__c,
                    METALIZATION_MOQ1__c,METALIZATION_MOQ2__c,METALIZATION_MOQ3__c,METALIZATION_MOQ4__c,
                    LABLE_FIXING_MOQ1__c,LABLE_FIXING_MOQ2__c,LABLE_FIXING_MOQ3__c,LABLE_FIXING_MOQ4__c,
                    Total_Deco_Charges_MOQ_1__c,Total_Deco_Charges_MOQ_2__c,Total_Deco_Charges_MOQ_3__c,Total_Deco_Charges_MOQ_4__c,
                    Specify_Other_Deco_Charges__c,Specify_Deco_Process_Charges__c,Specify_Other_Charges__c,
                    PRODUCTION_MOLD_PRICING__c,TOTAL_MOLD_COST__c,LeadTime__c,CreatedById,Terms_and_Conditions__c,
                    UNIT_TOOL_PRICING_INC_SAMPLING__c,Other_Charges__c,
                    Lead_Time_sampling__c, 
                    LeadTime_Commercial_tooling__c, LeadTime_Production__c,ContactId,Contact.Name, Contact.Account.Name, toLabel(Payment_Terms__c), toLabel(Inco_Term__c), CurrencyIsoCode, 
                    ANNUAL_QTY__c, CreatedBy.Name, Account_Name__c,Project_Number__c,PDI__c,External_Treat__c,Internal_Treat__c,Fire_Polish__c,
                    OCA__c,OCB__c,OCC__c,OCD__c,OCE__c,OCF__c,OCG__c,OCH__c,OCI__c,OCJ__c,OCK__c,OCL__c,
                    Ship_To_Party__c, Ship_To_Party__r.Name, Address_Line_1_Ship_to_Party__c, Address_Line_2_Ship_to_Party__c, Address_Line_3_Ship_to_Party__c, 
                    Country_Ship_to_Party__c, Region_Ship_to_Party__c, Zip_Postal_Code_Ship_to_Party__c,
                    Bill_To_Party__c,Bill_To_Party__r.Name,Address_Line_1_Bill_to_Party__c,Address_Line_2_Bill_to_Party__c,Address_Line_3_Bill_to_Party__c,
                    Country_Bill_to_Party__c,Region_Bill_to_Party__c,Zip_Postal_Code_Bill_to_Party__c,
                    REMARKS__c,Pallet_Charges_Per_Pallet__c,Pallet_Charges_Per_1000_pcs__c,Storage_Charges_Per_Pallet__c,Storage_Charges_Per_1000_pcs__c,
                    
                    (SELECT Id, toLabel(Plant__c), Product_NeckFinish__c, Pallet_Type__c, Description,Additional_Remarks_Charges__c, Product2Id 
                     FROM QuoteLineItems ORDER By CreatedDate DESC) 
                    from Quote Where Id =:this.recordId Order By CreatedDate DESC LIMIT 1];
        
        // Fetch product info related to first QuoteLineItem
        Product2 product = [Select Id,ProductCode,toLabel(Material_Group__c),toLabel(Material_Group_3__c),Material_Category__c,Name, toLabel(Glass_Colour__c), toLabel(Glass_Type__c),StockKeepingUnit, (Select Id, Material__c from Order_Line_Items__r) from Product2 Where Id =:qt.QuoteLineItems[0].Product2Id];
        
        // Get Contact info for Account
        List<Contact> conList = [Select Id, Name from Contact Where AccountId =: qt.AccountId Order By CreatedDate DESC LIMIT 1];
        
        //PGP Address - MetaData
        String countryCode = String.valueOf(qt.PGP_Address__c);
        if (String.isNotBlank(countryCode)) {
            countryCode = countryCode.trim().toUpperCase().replace(' ', '_');
            List<PGP_Address__mdt> metaList = [SELECT Address__c FROM PGP_Address__mdt WHERE DeveloperName = :('PGP_' + countryCode + '_ADDRESS' ) LIMIT 1];
            if (!metaList.isEmpty()) {
                quoteData.PGPAddress = metaList[0].Address__c;
            }
        }
        // ---------- Populate wrapper fields ----------
        
        quoteData.customerNumber = (qt.Account.AccountNumber != null && qt.Account.AccountNumber != '') ? qt.Account.AccountNumber: qt.Account.Accout_Status__c;
        quoteData.customerName = qt.Account.Name;
        quoteData.currencyType = qt.CurrencyIsoCode;
        quoteData.quotationDate = String.valueOf(System.now().Date());
        
        quoteData.quotationNumber = qt.QuoteNumber;
        quoteData.customerContact = qt.ContactId != null ? qt.Contact.Name : ''; 
        quoteData.partDescription = qt.QuoteLineItems.size() > 0 ? qt.QuoteLineItems[0].Description : null;
        quoteData.plantOfManufacturing = String.valueOf(qt.QuoteLineItems.size() > 0 ? qt.QuoteLineItems[0].Plant__c: null);
        
        quoteData.projectNumber = qt.Project_Number__c !=null ? qt.Project_Number__c :'NA';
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
        
        quoteData.otherCharges1 = qt.Specify_Other_Deco_Charges__c;
        quoteData.otherCharges2 = qt.Specify_Deco_Process_Charges__c;
        quoteData.otherCharges3 = qt.Specify_Other_Charges__c;
        
        quoteData.externalTreat = qt.External_Treat__c;
        quoteData.internalTreat = qt.Internal_Treat__c;
        quoteData.firePolish = qt.Fire_Polish__c;
        quoteData.neckFinish = qt.QuoteLineItems.size() > 0 ? qt.QuoteLineItems[0].Product_NeckFinish__c : null;
      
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
        
        // ---------- Build Ship To Party Address ----------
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
        
        quoteData.DeliveryCompanyName = qt.Ship_To_Party__r != null ? qt.Ship_To_Party__r.Name : '';
        quoteData.GlassColour = product.Glass_Colour__c;
        quoteData.DecoProcess = product.Material_Group_3__c;
        quoteData.unitToolPricingIncSampling = String.valueOf(qt.UNIT_TOOL_PRICING_INC_SAMPLING__c);
        
        // ---------- Initialize production run prices ----------
        quoteData.productionRunPrices = new List<PriceData>();
        quoteData.showGlassPrice = false;
        //quoteData.showTotal = false;
        
        addRunSizeIfPresent(qt.MOQ1__c, qt.GLASSPRICEMOQ1__c);
        addRunSizeIfPresent(qt.MOQ2__c, qt.GLASSPRICEMOQ2__c);
        addRunSizeIfPresent(qt.MOQ3__c, qt.GLASSPRICEMOQ3__c);
        addRunSizeIfPresent(qt.MOQ4__c, qt.GLASSPRICEMOQ4__c);
        
        // ---------- Initialize Deco MOQs ----------
        quoteData.decoMoqPrices = new List<PriceData>();
        quoteData.showDecoMoq = false;
        quoteData.showAcidFrostedPrice = false;
        quoteData.showScreenedPrice = false;
        quoteData.showSprayedPrice = false;
        quoteData.showHotFoilPrice = false;
        quoteData.showTwoPassScreenedPrice = false;
        quoteData.showMatalization = false;
        quoteData.showLableFixing = false;
        quoteData.showOtherValueA = false;
        quoteData.showOtherValueB = false;
        quoteData.showOtherValueC = false;
        quoteData.showTotal = false;
        
        
        addDecoRunSizeIfPresent(qt.DECOMOQ1__c, qt.ACID_FROSTED_PRICE_MOQ1__c, qt.SCREENED_PRICE_MOQ1__c,
                                qt.SPRAYED_PRICE_MOQ1__c, qt.HOT_FOIL_PRICE_MOQ1__c,
                                qt.TWO_PASS_SCREENED_PRICE_MOQ1__c, qt.METALIZATION_MOQ1__c,qt.LABLE_FIXING_MOQ1__c,
                                qt.OCA__c,qt.OCE__c,qt.OCI__c,qt.Total_Deco_Charges_MOQ_1__c);
        
        addDecoRunSizeIfPresent(qt.DECOMOQ2__c, qt.ACID_FROSTED_PRICE_MOQ2__c, qt.SCREENED_PRICE_MOQ2__c,
                                qt.SPRAYED_PRICE_MOQ2__c, qt.HOT_FOIL_PRICE_MOQ2__c,
                                qt.TWO_PASS_SCREENED_PRICE_MOQ2__c, qt.METALIZATION_MOQ2__c,qt.LABLE_FIXING_MOQ2__c,
                                qt.OCB__c,qt.OCF__c,qt.OCJ__c,qt.Total_Deco_Charges_MOQ_2__c);
        
        addDecoRunSizeIfPresent(qt.DECOMOQ3__c, qt.ACID_FROSTED_PRICE_MOQ3__c, qt.SCREENED_PRICE_MOQ3__c,
                                qt.SPRAYED_PRICE_MOQ3__c, qt.HOT_FOIL_PRICE_MOQ3__c,
                                qt.TWO_PASS_SCREENED_PRICE_MOQ3__c, qt.METALIZATION_MOQ3__c,qt.LABLE_FIXING_MOQ3__c,
                                qt.OCC__c,qt.OCG__c,qt.OCK__c,qt.Total_Deco_Charges_MOQ_3__c);
        
        addDecoRunSizeIfPresent(qt.DECOMOQ4__c, qt.ACID_FROSTED_PRICE_MOQ4__c, qt.SCREENED_PRICE_MOQ4__c,
                                qt.SPRAYED_PRICE_MOQ4__c, qt.HOT_FOIL_PRICE_MOQ4__c,
                                qt.TWO_PASS_SCREENED_PRICE_MOQ4__c, qt.METALIZATION_MOQ4__c,qt.LABLE_FIXING_MOQ4__c,
                                qt.OCD__c,qt.OCH__c,qt.OCL__c,qt.Total_Deco_Charges_MOQ_4__c);
        
        // ---------- Other Quote details ----------
        quoteData.pallets = qt.QuoteLineItems.size() > 0 ? qt.QuoteLineItems[0].Pallet_Type__c : null;
        quoteData.palletCharges = (qt.Pallet_Charges_Per_Pallet__c != null && qt.Pallet_Charges_Per_Pallet__c != '') ? String.valueOf(qt.Pallet_Charges_Per_Pallet__c) :
        (qt.Pallet_Charges_Per_1000_pcs__c != null && qt.Pallet_Charges_Per_1000_pcs__c != '') ? String.valueOf(qt.Pallet_Charges_Per_1000_pcs__c) : null;
        quoteData.packaging = qt.Packaging__c;
        quoteData.otherCharges = qt.Other_Charges__c;
        quoteData.unitToolIncPricing = String.valueOf(qt.UNIT_TOOL_PRICING_INC_SAMPLING__c);
        quoteData.productionMoldPricing = String.valueOf(qt.PRODUCTION_MOLD_PRICING__c);
        quoteData.totalMoldCost = String.valueOf(qt.TOTAL_MOLD_COST__c);
        quoteData.annualQuantity = qt.ANNUAL_QTY__c;
        quoteData.paymentTerms = qt.Payment_Terms__c;
        quoteData.incoterm = qt.Inco_Term__c;
        quoteData.remarks = qt.REMARKS__c;
        quoteData.storage = (qt.Storage_Charges_Per_Pallet__c != null && qt.Storage_Charges_Per_Pallet__c != '') ? String.valueOf(qt.Storage_Charges_Per_Pallet__c) :
        (qt.Storage_Charges_Per_1000_pcs__c != null && qt.Storage_Charges_Per_1000_pcs__c != '') ? String.valueOf(qt.Storage_Charges_Per_1000_pcs__c) : null;
        quoteData.leadSampling = qt.Lead_Time_sampling__c;
        quoteData.leadtooling = qt.LeadTime_Commercial_tooling__c;
        quoteData.leadProduction = qt.LeadTime_Production__c;
        quoteData.stdLeadTime = qt.LeadTime__c;
        quoteData.termsAndConditions = qt.Terms_and_Conditions__c;
        quoteData.name = product.Name;
        // ---------- Show Mold Participation if any pricing exists ----------
        quoteData.showMoldParticipation = false;
        
        if (
            (qt.PRODUCTION_MOLD_PRICING__c != null && qt.PRODUCTION_MOLD_PRICING__c != 0) ||
            (qt.UNIT_TOOL_PRICING_INC_SAMPLING__c != null && qt.UNIT_TOOL_PRICING_INC_SAMPLING__c != 0) ||
            (qt.TOTAL_MOLD_COST__c != null && qt.TOTAL_MOLD_COST__c != 0)) { quoteData.showMoldParticipation = true; }

    } 
    
    // Add production run size to wrapper if present
    private void addRunSizeIfPresent(Decimal runSizeVal, Decimal glassPrice ) {
        if (runSizeVal != null && runSizeVal != 0) {
            PriceData pd = new PriceData();
            pd.runSize = String.valueOf(runSizeVal);
            pd.glassPrice = (glassPrice != null) ? String.valueOf(glassPrice) : null;
            //pd.total = (totalPrice != null) ? String.valueOf(totalPrice) : null;
            quoteData.productionRunPrices.add(pd);
        }
        
        // Set visibility flags if any value exists
        if (glassPrice != null && glassPrice != 0) {
            quoteData.showGlassPrice = true;
        }
        
    }
    // Add Deco MOQs to wrapper if present
    private void addDecoRunSizeIfPresent(Decimal runSizeVal, Decimal acidFrostedPrice, Decimal screenedPrice,Decimal sprayedPrice, Decimal hotFoilPrice, Decimal twoPassScreenedPrice,
                                         Decimal matalization, Decimal lableFixing, Decimal otherValueA, Decimal otherValueB, Decimal otherValueC, Decimal totalPrice) {
                                             
                                             if (runSizeVal != null && runSizeVal != 0) {
                                                 PriceData pd = new PriceData();
                                                 pd.runSize = String.valueOf(runSizeVal);
                                                 pd.acidFrostedPrice = (acidFrostedPrice != null) ? String.valueOf(acidFrostedPrice) : null;
                                                 pd.screenedPrice = (screenedPrice != null) ? String.valueOf(screenedPrice) : null;
                                                 pd.sprayedPrice = (sprayedPrice != null) ? String.valueOf(sprayedPrice) : null;
                                                 pd.hotFoilPrice = (hotFoilPrice != null) ? String.valueOf(hotFoilPrice) : null;
                                                 pd.twoPassScreenedPrice = (twoPassScreenedPrice != null) ? String.valueOf(twoPassScreenedPrice) : null;
                                                 pd.matalization = (matalization != null) ? String.valueOf(matalization) : null;
                                                 pd.lablefixing = (lableFixing != null) ? String.valueOf(lableFixing) : null;
                                                 pd.otherValueA = (otherValueA != null) ? String.valueOf(otherValueA) : null;
                                                 pd.otherValueB = (otherValueB != null) ? String.valueOf(otherValueB) : null;
                                                 pd.otherValueC = (otherValueC != null) ? String.valueOf(otherValueC) : null;
                                                 pd.total = (totalPrice != null) ? String.valueOf(totalPrice) : null;
                                                 quoteData.decoMoqPrices.add(pd);
                                             }
                                             if (runSizeVal != null && runSizeVal != 0) {
                                                 quoteData.showDecoMoq = true;
                                             }
                                             
                                             if (acidFrostedPrice != null && acidFrostedPrice != 0) {
                                                 quoteData.showAcidFrostedPrice = true;
                                             }
                                             if (screenedPrice != null && screenedPrice != 0) {
                                                 quoteData.showScreenedPrice = true;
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
                                             if (otherValueA != null && otherValueA != 0) {
                                                 quoteData.showOtherValueA = true;
                                             }
                                             if (otherValueB != null && otherValueB != 0) {
                                                 quoteData.showOtherValueB = true;
                                             }
                                             if (otherValueC != null && otherValueC != 0) {
                                                 quoteData.showOtherValueC = true;
                                             }
                                             if (totalPrice != null && totalPrice != 0 ) {
                                                 quoteData.showTotal = true;
                                             }
                                             
                                         }
    
    // Method to save PDF to QuoteDocument asynchronously
    public PageReference savePdfToQuoteDocument() {
        if(recordId == null){
            ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.ERROR,'Record Id is missing.'));
            return null;
        }
        
        // Enqueue asynchronous job to generate PDF
        System.enqueueJob(new QuotePDFGenerator(recordId,'Non US'));
        
        ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.CONFIRM,'PDF generation started. It will be attached shortly.'));
        return null;
    }
    
}