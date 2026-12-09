/*
Inbound SAP -> Salesforce product payload (consumed by Product2Int).

Property names are the exact element names from the SAP Product XSD
(ProductCreate / ProductUpdate). Do not rename them: Product2Int serializes
this wrapper and looks each key up in FieldsMapping__c (SAP_Api_Name__c) to
find the Product2 field(s) that receive the value.

PRODUCT_PLANT_DETAILS and PRODUCT_UOM_DETAILS are nested lists and are NOT
mapped through FieldsMapping__c; Product2Int writes them to
Product_Plant_Details__c and Unit_of_Measure_Details__c directly.

Property types follow the XSD: numeric XSD types are Decimal, everything else
is String. Numbers that arrive as JSON strings ("12.5") are still accepted,
and Product2Int converts values to the type of the mapped Salesforce field.
*/
public class Product2Wrapper {
    public Decimal VOLUM;
    public String UOM;
    public Decimal Practical_Fill_Capacity;
    public String Material;
    public String Material_Type;
    public String Material_Descr;
    public String Material_Group;
    public String Material_Group1;
    public String Material_Group2;
    public String Material_Group3;
    public String Material_Group4;
    public String Material_Group5;
    public Decimal Gross_Weight;
    public Decimal Net_Weight;
    public Decimal GLASS_CONTR_WIDTH_DIAMETER_MM;
    public Decimal GLASS_CONTR_HEIGHT_MM;
    public Decimal GLASS_CONTR_LENGTH_MM;
    public String GLASS_CONTR_BODY_SHAPE;
    // XSD type is numeric, but the Salesforce targets are text fields, so a
    // JSON number is accepted into these String properties as-is.
    public String GLASS_CODE;
    public String Glass_Colour;
    public String Finish;
    public String Ex_Mat_Grp;
    public String Division;
    public String ACTIVE;
    //public String Created_By;
    //public String Lastmodify_By;
    public String Brand_Name;
    public String Customer_Name;
    public String CUSTOMER_CODE;
    public String Drawing_No;
    public String Pieces_Per_Pack;
    public String Mold_No;
    public String PDI;
    public String Stock_Type;
    public String External_Treatment;
    public String Internal_Treatment;
    public String Packaging_Style;
    // XSD element "Sort". 'Sort' is a reserved identifier in Apex, so the property
    // is called SAP_Sort; Product2Int translates the payload key "Sort" to this
    // property and back, and FieldsMapping__c still uses SAP_Api_Name__c = 'Sort'.
    public String SAP_Sort;
    public String Fire_Polish;
    public String Material_Category;
    public String Quality_Level;
    public String MRN_No;

    // Nested lists (handled separately from the Product2 field mapping)
    public List<UomDetail> PRODUCT_UOM_DETAILS;
    public List<PlantDetail> PRODUCT_PLANT_DETAILS;

    // PRODUCT_PLANT_DETAILS -> Product_Plant_Details__c
    public class PlantDetail {
        public String PLANT;
        public String Weighted_Avg_Cost;
        public String Standard_Price;
        public String Currency_Code;
    }

    // PRODUCT_UOM_DETAILS -> Unit_of_Measure_Details__c
    public class UomDetail {
        public String Alternative_UOM;
        public String Alternative_UOM_ISO;
        public String Numerator;
        public String Denominator;
        public String EAN_UPC;
        public String EAN_Category;
        public String Length;
        public String Width;
        public String Height;
        public String Dimension_Unit;
        public String Dimension_Unit_ISO;
        public String Volume;
        public String Volume_Unit;
        public String Volume_Unit_ISO;
        public String Gross_Weight;
        public String Weight_Unit;
        public String Weight_Unit_ISO;
        public String Lower_Level_UOM;
        public String Lower_Level_UOM_ISO;
        public String Internal_Characteristic;
        public String UOM_Sort_Number;
        public String Leading_Batch_UOM;
        public String Valuated_Batch_UOM;
        public String Characteristic_Unit;
        public String Characteristic_Unit_ISO;
        public String GTIN_Variant;
        public String Net_Weight;
        public String No_of_Lower_Level_Units;
        public String EWM_CW_UOM_Category;
    }
}