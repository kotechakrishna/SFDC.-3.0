@isTest
private class Product2IntTest {

    // SAP key -> Product2 field. Keys not listed here (Created_By, Lastmodify_By)
    // have no Product2 field; they are ignored while the payload has no value
    // for them and rejected when it does.
    private static final Map<String, String> PRODUCT_MAPPINGS = new Map<String, String>{
        'ACTIVE' => 'IsActive',
        'Division' => 'LoB__c',
        'Ex_Mat_Grp' => 'Family',
        'Finish' => 'Neck_Finish__c',
        'GLASS_CODE' => 'Glass_Type__c',
        'GLASS_CONTR_BODY_SHAPE' => 'Shape__c',
        'GLASS_CONTR_HEIGHT_MM' => 'Height__c',
        'GLASS_CONTR_WIDTH_DIAMETER_MM' => 'Diameter__c',
        'Gross_Weight' => 'Weight__c',
        'Material_Descr' => 'Name',
        'Material_Group' => 'Material_Group__c',
        'Material_Group1' => 'Material_Group_1__c',
        'Material_Group2' => 'Material_Group_2__c',
        'Material_Group3' => 'Material_Group_3__c',
        'Material_Group4' => 'Material_Group_4__c',
        'Material_Type' => 'Product_Type__c',
        'Practical_Fill_Capacity' => 'OFC__c',
        'UOM' => 'QuantityUnitOfMeasure',
        'Brand_Name' => 'Brand_Name__c',
        'Customer_Name' => 'Customer_Name__c',
        'Drawing_No' => 'Drawing_No__c',
        'Glass_Colour' => 'Glass_Colour__c',
        'GLASS_CONTR_LENGTH_MM' => 'Glass_Contr_Length_mm__c',
        'Material_Group5' => 'Material_Group_5__c',
        'Net_Weight' => 'Net_Weight__c',
        'Pieces_Per_Pack' => 'Pieces_Per_Pack__c',
        'Mold_No' => 'Mold_No__c',
        'VOLUM' => 'Capacity__c',
        'PDI' => 'PDI__c',
        'Stock_Type' => 'Stock_Type__c',
        'External_Treatment' => 'External_Treatment__c',
        'Internal_Treatment' => 'Internal_Treatment__c',
        'Packaging_Style' => 'Packaging_Style__c',
        'Sort' => 'Sort_Code__c',
        'Fire_Polish' => 'Fire_Polish__c',
        'Material_Category' => 'Material_Category__c',
        'Quality_Level' => 'Quality_Level__c',
        'MRN_No' => 'MRN_No__c'
    };

    @TestSetup
    static void setup() {
        List<FieldsMapping__c> mappings = new List<FieldsMapping__c>();
        for (String sapKey : PRODUCT_MAPPINGS.keySet()) {
            mappings.add(newMapping(sapKey, PRODUCT_MAPPINGS.get(sapKey), 'Product2'));
        }
        // Material feeds two Product2 fields
        mappings.add(newMapping('Material', 'ProductCode', 'Product2'));
        mappings.add(newMapping('Material', 'Unique_Product_SKU__c', 'Product2'));
        insert mappings;
    }

    private static FieldsMapping__c newMapping(String sapKey, String sfField, String sfObject) {
        return new FieldsMapping__c(
            SAP_Api_Name__c = sapKey,
            Salesforce_API_Name__c = sfField,
            Salesforce_Object__c = sfObject,
            isActive__c = true
        );
    }

    private static String firstActiveValue(Schema.SObjectField field) {
        for (Schema.PicklistEntry pe : field.getDescribe().getPicklistValues()) {
            if (pe.isActive()) {
                return pe.getValue();
            }
        }
        return null;
    }

    private static String validPlant() {
        return firstActiveValue(Product_Plant_Details__c.Manufacturing_Plant__c);
    }

    private static String validUom() {
        return firstActiveValue(Unit_of_Measure_Details__c.Alternative_UOM__c);
    }

    // One product object literal. extraJson: raw JSON members to append (no
    // leading comma), or null.
    private static String product(String material, String extraJson) {
        String json = '{"Material":"' + material + '","Material_Descr":"Test ' + material
            + '","ACTIVE":"X","UOM":"EA","Brand_Name":"Test brand"';
        if (extraJson != null) {
            json += ',' + extraJson;
        }
        return json + '}';
    }

    // plantsJson: raw JSON literal for PRODUCT_PLANT_DETAILS, or null to omit the key.
    private static String body(String material, String plantsJson) {
        return '[' + product(material,
            plantsJson == null ? null : '"PRODUCT_PLANT_DETAILS":' + plantsJson) + ']';
    }

    private static RestResponse send(String httpMethod, String payload) {
        // CreateCurrenyPriceBookEntries (Product2Trigger after-insert action) needs a
        // standard pricebook that does not exist in the test context. It is unrelated
        // to what is under test here, so bypass it.
        MetadataTriggerHandler.bypass('CreateCurrenyPriceBookEntries');
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/product2';
        req.httpMethod = httpMethod;
        req.requestBody = Blob.valueOf(payload);
        RestResponse res = new RestResponse();
        RestContext.request = req;
        RestContext.response = res;
        Product2Int.upsertProduct2();
        return res;
    }

    private static RestResponse put(String payload) {
        return send('PUT', payload);
    }

    private static Integer plantCount(String material) {
        return [
            SELECT COUNT() FROM Product_Plant_Details__c
            WHERE Product__r.ProductCode = :material
        ];
    }

    private static Integer uomCount(String material) {
        return [
            SELECT COUNT() FROM Unit_of_Measure_Details__c
            WHERE Product__r.ProductCode = :material
        ];
    }

    private static Product2 productByCode(String code) {
        return [
            SELECT Id, Name, ProductCode, Unique_Product_SKU__c, IsActive, PDI__c, Fire_Polish__c,
                   Height__c, Glass_Type__c, Sort_Code__c, Brand_Name__c
            FROM Product2 WHERE ProductCode = :code
        ];
    }

    private static Product2 insertProduct(String name, String code, String sku) {
        MetadataTriggerHandler.bypass('CreateCurrenyPriceBookEntries');
        Product2 p = new Product2(Name = name, ProductCode = code, Unique_Product_SKU__c = sku);
        insert p;
        return p;
    }

    private static void assertCreated(RestResponse res, String material) {
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        System.assert(res.responseBody.toString().contains('Record Created'), res.responseBody.toString());
        System.assertEquals(1, [SELECT COUNT() FROM Product2 WHERE ProductCode = :material]);
    }

    // ---- PUT: create or update, matched on ProductCode ----

    @isTest
    static void put_newProduct_createsProduct() {
        RestResponse res = put(body('MAT-P1', null));
        assertCreated(res, 'MAT-P1');
        Product2 p = productByCode('MAT-P1');
        System.assertEquals('MAT-P1', p.Unique_Product_SKU__c);
        System.assertEquals(true, p.IsActive);
        System.assertEquals('Test brand', p.Brand_Name__c);
    }

    @isTest
    static void put_existingProductCode_updatesProduct() {
        Product2 existing = insertProduct('Old name', 'MAT-P2', 'MAT-P2');
        RestResponse res = put(body('MAT-P2', null));
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        System.assert(res.responseBody.toString().contains('Record Updated'), res.responseBody.toString());
        System.assertEquals(1, [SELECT COUNT() FROM Product2 WHERE ProductCode = 'MAT-P2']);
        Product2 updated = productByCode('MAT-P2');
        System.assertEquals(existing.Id, updated.Id);
        System.assertEquals('Test MAT-P2', updated.Name);
    }

    @isTest
    static void put_matchesOnProductCodeWhenSkuDiffers_keepsExistingSku() {
        // ProductCode is the matching key; an existing SKU is never changed.
        Product2 existing = insertProduct('Legacy', 'MAT-P3', 'LEGACY-SKU-P3');
        RestResponse res = put(body('MAT-P3', null));
        System.assert(res.responseBody.toString().contains('Record Updated'), res.responseBody.toString());
        Product2 updated = productByCode('MAT-P3');
        System.assertEquals(existing.Id, updated.Id);
        System.assertEquals('Test MAT-P3', updated.Name);
        System.assertEquals('LEGACY-SKU-P3', updated.Unique_Product_SKU__c);
    }

    @isTest
    static void put_productCodeMatchWithBlankSku_fillsSku() {
        Product2 existing = insertProduct('Legacy', 'MAT-P12', null);
        RestResponse res = put(body('MAT-P12', null));
        System.assert(res.responseBody.toString().contains('Record Updated'), res.responseBody.toString());
        Product2 updated = productByCode('MAT-P12');
        System.assertEquals(existing.Id, updated.Id);
        System.assertEquals('MAT-P12', updated.Unique_Product_SKU__c);
    }

    @isTest
    static void put_skuHeldByOtherProduct_reportsConflictAndSavesNothing() {
        // A has the ProductCode but no SKU; B already holds the Material as its SKU.
        Product2 a = insertProduct('Product A', 'MAT-P13', null);
        Product2 b = insertProduct('Product B', 'OTHER-P13', 'MAT-P13');
        RestResponse res = put(body('MAT-P13', null));
        String out = res.responseBody.toString();
        System.assertEquals(400, res.statusCode, out);
        System.assert(out.contains('already belongs to product ' + b.Id), out);
        System.assertEquals('Product A', [SELECT Name FROM Product2 WHERE Id = :a.Id].Name);
        System.assertEquals('Product B', [SELECT Name FROM Product2 WHERE Id = :b.Id].Name);
    }

    @isTest
    static void put_noProductCodeMatch_fallsBackToSku() {
        Product2 existing = insertProduct('Legacy', null, 'MAT-P4');
        RestResponse res = put(body('MAT-P4', null));
        System.assert(res.responseBody.toString().contains('Record Updated'), res.responseBody.toString());
        Product2 updated = productByCode('MAT-P4');
        System.assertEquals(existing.Id, updated.Id);
    }

    @isTest
    static void put_mixedBatch_createsAndUpdates() {
        insertProduct('Old name', 'MAT-P5A', 'MAT-P5A');
        RestResponse res = put('[' + product('MAT-P5A', null) + ',' + product('MAT-P5B', null) + ']');
        String out = res.responseBody.toString();
        System.assertEquals(200, res.statusCode, out);
        System.assert(out.contains('Record Updated'), out);
        System.assert(out.contains('Record Created'), out);
        System.assertEquals(1, [SELECT COUNT() FROM Product2 WHERE ProductCode = 'MAT-P5A']);
        System.assertEquals(1, [SELECT COUNT() FROM Product2 WHERE ProductCode = 'MAT-P5B']);
    }

    @isTest
    static void put_duplicateMaterialInPayload_savesOnce() {
        insertProduct('Old name', 'MAT-P6', 'MAT-P6');
        String one = product('MAT-P6', null);
        RestResponse res = put('[' + one + ',' + one + ']');
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        System.assertEquals(1, [SELECT COUNT() FROM Product2 WHERE ProductCode = 'MAT-P6']);
    }

    @isTest
    static void put_sharedProductCode_reportsErrorAndSavesNothing() {
        insertProduct('First', 'MAT-P7', 'MAT-P7-A');
        insertProduct('Second', 'MAT-P7', 'MAT-P7-B');
        RestResponse res = put(body('MAT-P7', null));
        System.assertEquals(400, res.statusCode, res.responseBody.toString());
        System.assert(res.responseBody.toString().contains('Multiple products found'), res.responseBody.toString());
        System.assertEquals(0, [SELECT COUNT() FROM Product2 WHERE Name = 'Test MAT-P7']);
    }

    @isTest
    static void put_blankMaterial_reportsError() {
        RestResponse res = put(body('', null));
        System.assertEquals(400, res.statusCode, res.responseBody.toString());
        System.assert(res.responseBody.toString().contains('Material is required'), res.responseBody.toString());
    }

    @isTest
    static void put_topLevelObjectBody_isAccepted() {
        RestResponse res = put(product('MAT-P10', null));
        assertCreated(res, 'MAT-P10');
    }

    @isTest
    static void put_emptyBody_returns400() {
        System.assertEquals(400, put('').statusCode);
        System.assertEquals(400, put('[]').statusCode);
    }

    @isTest
    static void put_invalidJson_returns500() {
        System.assertEquals(500, put('not json').statusCode);
    }

    // ---- FieldsMapping__c handling ----

    @isTest
    static void put_unmappedFieldWithValue_reportsFieldError() {
        delete [SELECT Id FROM FieldsMapping__c WHERE SAP_Api_Name__c = 'Brand_Name'];
        RestResponse res = put(body('MAT-P11', null)); // body always sends Brand_Name
        System.assertEquals(400, res.statusCode);
        System.assert(res.responseBody.toString().contains('Brand_Name'), res.responseBody.toString());
        System.assertEquals(0, [SELECT COUNT() FROM Product2 WHERE ProductCode = 'MAT-P11']);
    }

    @isTest
    static void put_unmappedKeyWithoutValue_isIgnored() {
        delete [SELECT Id FROM FieldsMapping__c WHERE SAP_Api_Name__c = 'Mold_No'];
        // Mold_No is not sent; Created_By has no mapping and is sent empty.
        RestResponse res = put('[' + product('MAT-M1', '"Created_By":""') + ']');
        assertCreated(res, 'MAT-M1');
    }

    @isTest
    static void put_unmappedKeyWithValue_reportsError() {
        RestResponse res = put('[' + product('MAT-M2', '"Created_By":"SAPUSER"') + ']');
        System.assertEquals(400, res.statusCode, res.responseBody.toString());
        System.assert(res.responseBody.toString().contains('Created_By'), res.responseBody.toString());
    }

    @isTest
    static void put_mappingToUnknownProduct2Field_reportsError() {
        delete [SELECT Id FROM FieldsMapping__c WHERE SAP_Api_Name__c = 'Mold_No'];
        insert newMapping('Mold_No', 'No_Such_Field__c', 'Product2');
        RestResponse res = put('[' + product('MAT-M3', '"Mold_No":"M-1"') + ']');
        System.assertEquals(400, res.statusCode, res.responseBody.toString());
        System.assert(res.responseBody.toString().contains('No_Such_Field__c'), res.responseBody.toString());
        System.assertEquals(0, [SELECT COUNT() FROM Product2 WHERE ProductCode = 'MAT-M3']);
    }

    @isTest
    static void put_partialPayload_keepsMissingAndClearsEmpty() {
        Product2 existing = insertProduct('Old name', 'MAT-M6', 'MAT-M6');
        existing.Mold_No__c = 'M-OLD';
        existing.Drawing_No__c = 'D-OLD';
        update existing;

        // Mold_No and Drawing_No not sent: both kept.
        RestResponse res = put(body('MAT-M6', null));
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        Product2 p = [SELECT Mold_No__c, Drawing_No__c, Name FROM Product2 WHERE Id = :existing.Id];
        System.assertEquals('M-OLD', p.Mold_No__c);
        System.assertEquals('D-OLD', p.Drawing_No__c);
        System.assertEquals('Test MAT-M6', p.Name);

        // Mold_No sent empty: cleared. Drawing_No sent with a value: replaced.
        res = put('[' + product('MAT-M6', '"Mold_No":"","Drawing_No":"D-NEW"') + ']');
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        p = [SELECT Mold_No__c, Drawing_No__c FROM Product2 WHERE Id = :existing.Id];
        System.assertEquals(null, p.Mold_No__c);
        System.assertEquals('D-NEW', p.Drawing_No__c);
    }

    @isTest
    static void put_valuesAreConvertedToMappedFieldTypes() {
        // Checkbox from 'X', number from a JSON number, text from a JSON number.
        RestResponse res = put('[' + product('MAT-M4',
            '"PDI":"X","GLASS_CONTR_HEIGHT_MM":12.5,"GLASS_CODE":7,"Sort":"A1"') + ']');
        assertCreated(res, 'MAT-M4');
        Product2 p = productByCode('MAT-M4');
        System.assertEquals(true, p.PDI__c);
        System.assertEquals(false, p.Fire_Polish__c); // not sent
        System.assertEquals(12.5, p.Height__c);
        System.assertEquals('7', p.Glass_Type__c);
        System.assertEquals('A1', p.Sort_Code__c);
    }

    @isTest
    static void put_valueNotFittingMappedFieldType_reportsError() {
        // Stock_Type mapped onto a number field, payload sends text.
        delete [SELECT Id FROM FieldsMapping__c WHERE SAP_Api_Name__c = 'Stock_Type'];
        insert newMapping('Stock_Type', 'Height__c', 'Product2');
        RestResponse res = put('[' + product('MAT-M5', '"Stock_Type":"abc"') + ']');
        System.assertEquals(400, res.statusCode, res.responseBody.toString());
        System.assert(res.responseBody.toString().contains('Stock_Type'), res.responseBody.toString());
        System.assertEquals(0, [SELECT COUNT() FROM Product2 WHERE ProductCode = 'MAT-M5']);
    }

    // ---- XSD structure: root / ProductCreate / ProductUpdate ----

    @isTest
    static void put_xsdRootStructure_createsAndUpdates() {
        insertProduct('Old name', 'MAT-X1', 'MAT-X1');
        // ProductCreate as a list, ProductUpdate as a single object
        String payload = '{"root":{"ProductCreate":[' + product('MAT-X2', null) + '],'
            + '"ProductUpdate":' + product('MAT-X1', null) + '}}';
        RestResponse res = put(payload);
        String out = res.responseBody.toString();
        System.assertEquals(200, res.statusCode, out);
        System.assert(out.contains('Record Created'), out);
        System.assert(out.contains('Record Updated'), out);
        System.assertEquals('Test MAT-X1', productByCode('MAT-X1').Name);
        System.assertEquals(1, [SELECT COUNT() FROM Product2 WHERE ProductCode = 'MAT-X2']);
    }

    @isTest
    static void put_xsdStructureWithoutRoot_andEmptyCreate_isAccepted() {
        String payload = '{"ProductCreate":"","ProductUpdate":[' + product('MAT-X3', null) + ']}';
        RestResponse res = put(payload);
        assertCreated(res, 'MAT-X3');
    }

    @isTest
    static void put_xsdStructureWithNoProducts_returns400() {
        RestResponse res = put('{"root":{"ProductCreate":"","ProductUpdate":null}}');
        System.assertEquals(400, res.statusCode, res.responseBody.toString());
    }

    @isTest
    static void put_xsdStructure_sameMaterialInCreateAndUpdate_updateWins() {
        String payload = '{"root":{"ProductCreate":[' + product('MAT-X4', null) + '],'
            + '"ProductUpdate":[{"Material":"MAT-X4","Material_Descr":"Updated MAT-X4","ACTIVE":"X","UOM":"EA","Brand_Name":"B"}]}}';
        RestResponse res = put(payload);
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        System.assertEquals(1, [SELECT COUNT() FROM Product2 WHERE ProductCode = 'MAT-X4']);
        System.assertEquals('Updated MAT-X4', productByCode('MAT-X4').Name);
    }

    // ---- PRODUCT_PLANT_DETAILS ----

    @isTest
    static void put_plantVariants_doNotFail() {
        String plant = validPlant();
        System.assertNotEquals(null, plant, 'Manufacturing_Plant picklist has no active values');
        System.assertEquals(200, put(body('MAT-P8A', '""')).statusCode);
        System.assertEquals(200, put(body('MAT-P8B', 'null')).statusCode);
        System.assertEquals(200, put(body('MAT-P8C', null)).statusCode);
        System.assertEquals(200, put(body('MAT-P8D', '[]')).statusCode);
        System.assertEquals(200, put(body('MAT-P8E', '["", null, {"PLANT":""}, {}]')).statusCode);
        System.assertEquals(0, plantCount('MAT-P8A') + plantCount('MAT-P8B') + plantCount('MAT-P8C')
            + plantCount('MAT-P8D') + plantCount('MAT-P8E'));

        RestResponse res = put(body('MAT-P8F', '["", {"PLANT":"' + plant + '"}]'));
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        System.assertEquals(1, plantCount('MAT-P8F'));
    }

    @isTest
    static void put_singlePlantObjectAndRepeat_addsPlantOnce() {
        String payload = body('MAT-P9', '{"PLANT":"' + validPlant() + '"}');
        System.assertEquals(200, put(payload).statusCode);
        System.assertEquals(200, put(payload).statusCode);
        System.assertEquals(1, plantCount('MAT-P9'));
    }

    @isTest
    static void put_duplicatePlantInPayload_savesOnce() {
        String plant = validPlant();
        RestResponse res = put(body('MAT-PL1',
            '[{"PLANT":"' + plant + '"},{"PLANT":"' + plant + '"}]'));
        assertCreated(res, 'MAT-PL1');
        System.assertEquals(1, plantCount('MAT-PL1'));
    }

    @isTest
    static void put_invalidPlantCode_productSavedAndPlantErrorReported() {
        RestResponse res = put(body('MAT-BADPLANT', '[{"PLANT":"NOT_A_PLANT"}]'));
        System.assertEquals(200, res.statusCode);
        System.assertEquals(1, [SELECT COUNT() FROM Product2 WHERE ProductCode = 'MAT-BADPLANT']);
        System.assertEquals(0, plantCount('MAT-BADPLANT'));
        System.assert(res.responseBody.toString().contains('Plant NOT_A_PLANT'), res.responseBody.toString());
    }

    @isTest
    static void put_plantWithPrices_createsThenUpdatesSamePlantRecord() {
        String plant = validPlant();
        RestResponse res = put(body('MAT-PL2', '[{"PLANT":"' + plant
            + '","Weighted_Avg_Cost":"12.50","Standard_Price":"15","Currency_Code":"INR"}]'));
        assertCreated(res, 'MAT-PL2');
        Product_Plant_Details__c row = [
            SELECT Id, Manufacturing_Plant__c, Weighted_Avg_Cost__c, Standard_Price__c, Currency_Code__c
            FROM Product_Plant_Details__c WHERE Product__r.ProductCode = 'MAT-PL2'
        ];
        System.assertEquals(plant, row.Manufacturing_Plant__c);
        System.assertEquals(12.50, row.Weighted_Avg_Cost__c);
        System.assertEquals(15, row.Standard_Price__c);
        System.assertEquals('INR', row.Currency_Code__c);

        // Re-send with a new standard price only: same record, other values kept.
        res = put(body('MAT-PL2', '{"PLANT":"' + plant + '","Standard_Price":"20"}'));
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        System.assertEquals(1, plantCount('MAT-PL2'));
        Product_Plant_Details__c updated = [
            SELECT Id, Weighted_Avg_Cost__c, Standard_Price__c, Currency_Code__c
            FROM Product_Plant_Details__c WHERE Product__r.ProductCode = 'MAT-PL2'
        ];
        System.assertEquals(row.Id, updated.Id);
        System.assertEquals(20, updated.Standard_Price__c);
        System.assertEquals(12.50, updated.Weighted_Avg_Cost__c);
        System.assertEquals('INR', updated.Currency_Code__c);

        // Currency_Code sent empty: cleared; the prices are not sent and stay.
        res = put(body('MAT-PL2', '{"PLANT":"' + plant + '","Currency_Code":""}'));
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        updated = [
            SELECT Id, Weighted_Avg_Cost__c, Standard_Price__c, Currency_Code__c
            FROM Product_Plant_Details__c WHERE Product__r.ProductCode = 'MAT-PL2'
        ];
        System.assertEquals(null, updated.Currency_Code__c);
        System.assertEquals(20, updated.Standard_Price__c);
        System.assertEquals(12.50, updated.Weighted_Avg_Cost__c);
    }

    @isTest
    static void put_plantWithBadPrice_reportsErrorAndKeepsProduct() {
        String plant = validPlant();
        RestResponse res = put(body('MAT-PL3',
            '[{"PLANT":"' + plant + '","Standard_Price":"abc"}]'));
        String out = res.responseBody.toString();
        System.assertEquals(200, res.statusCode, out);
        System.assert(out.contains('Record Created'), out);
        System.assert(out.contains('Plant ' + plant), out);
        System.assertEquals(0, plantCount('MAT-PL3'));
    }

    // ---- PRODUCT_UOM_DETAILS ----

    private static String uomRow(String uom, String extraJson) {
        String json = '{"Alternative_UOM":"' + uom + '"';
        if (extraJson != null) {
            json += ',' + extraJson;
        }
        return json + '}';
    }

    private static String bodyWithUoms(String material, String uomsJson) {
        return '[' + product(material, '"PRODUCT_UOM_DETAILS":' + uomsJson) + ']';
    }

    @isTest
    static void put_uomDetails_createsThenUpdatesSameRecord() {
        String uom = validUom();
        System.assertNotEquals(null, uom, 'Unit_of_Measure picklist has no active values');
        RestResponse res = put(bodyWithUoms('MAT-U1', '[' + uomRow(uom,
            '"Alternative_UOM_ISO":"ZZ","Numerator":"12","Denominator":"1","Length":"1.5",'
            + '"Leading_Batch_UOM":"X","Valuated_Batch_UOM":"","EAN_UPC":"4006381333931"') + ']'));
        assertCreated(res, 'MAT-U1');
        Unit_of_Measure_Details__c row = [
            SELECT Id, Name, Alternative_UOM__c, Numerator__c, Denominator__c, Length__c,
                   Leading_Batch_UOM__c, Valuated_Batch_UOM__c, EAN_UPC__c
            FROM Unit_of_Measure_Details__c WHERE Product__r.ProductCode = 'MAT-U1'
        ];
        System.assertEquals('MAT-U1 - ' + uom, row.Name);
        System.assertEquals(uom, row.Alternative_UOM__c);
        System.assertEquals(12, row.Numerator__c);
        System.assertEquals(1, row.Denominator__c);
        System.assertEquals(1.5, row.Length__c);
        System.assertEquals(true, row.Leading_Batch_UOM__c);
        System.assertEquals(false, row.Valuated_Batch_UOM__c);
        System.assertEquals('4006381333931', row.EAN_UPC__c);

        // Same UOM again (as a single object, different case): updated, not duplicated.
        // Numerator replaced, EAN_UPC sent empty -> cleared, Length not sent -> kept.
        res = put(bodyWithUoms('MAT-U1', uomRow(uom.toLowerCase(), '"Numerator":"24","EAN_UPC":""')));
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        System.assertEquals(1, uomCount('MAT-U1'));
        Unit_of_Measure_Details__c updated = [
            SELECT Id, Numerator__c, Length__c, EAN_UPC__c, Leading_Batch_UOM__c
            FROM Unit_of_Measure_Details__c WHERE Product__r.ProductCode = 'MAT-U1'
        ];
        System.assertEquals(row.Id, updated.Id);
        System.assertEquals(24, updated.Numerator__c);
        System.assertEquals(1.5, updated.Length__c);
        System.assertEquals(null, updated.EAN_UPC__c);
        System.assertEquals(true, updated.Leading_Batch_UOM__c);
    }

    @isTest
    static void put_uomVariants_doNotFail() {
        String uom = validUom();
        System.assertEquals(200, put(bodyWithUoms('MAT-U2A', '""')).statusCode);
        System.assertEquals(200, put(bodyWithUoms('MAT-U2B', 'null')).statusCode);
        System.assertEquals(200, put(bodyWithUoms('MAT-U2C', '[]')).statusCode);
        System.assertEquals(200, put(bodyWithUoms('MAT-U2D', '["", null, {}]')).statusCode);
        System.assertEquals(0, uomCount('MAT-U2A') + uomCount('MAT-U2B')
            + uomCount('MAT-U2C') + uomCount('MAT-U2D'));

        // duplicate within the payload collapses to one record
        RestResponse res = put(bodyWithUoms('MAT-U2E',
            '[' + uomRow(uom, null) + ',' + uomRow(uom, null) + ']'));
        System.assertEquals(200, res.statusCode, res.responseBody.toString());
        System.assertEquals(1, uomCount('MAT-U2E'));
    }

    @isTest
    static void put_uomWithoutAlternativeUom_reportsErrorAndKeepsProduct() {
        RestResponse res = put(bodyWithUoms('MAT-U3', '[{"Numerator":"1"}]'));
        String out = res.responseBody.toString();
        System.assertEquals(200, res.statusCode, out);
        System.assert(out.contains('Record Created'), out);
        System.assert(out.contains('Alternative_UOM is required'), out);
        System.assertEquals(0, uomCount('MAT-U3'));
    }

    @isTest
    static void put_uomWithBadNumber_reportsErrorAndKeepsProduct() {
        String uom = validUom();
        RestResponse res = put(bodyWithUoms('MAT-U4', '[' + uomRow(uom, '"Numerator":"abc"') + ']'));
        String out = res.responseBody.toString();
        System.assertEquals(200, res.statusCode, out);
        System.assert(out.contains('UOM ' + uom), out);
        System.assertEquals(0, uomCount('MAT-U4'));
    }

    @isTest
    static void put_uomInvalidPicklistValue_reportsDmlError() {
        RestResponse res = put(bodyWithUoms('MAT-U5', '[' + uomRow('NOT_A_UOM', null) + ']'));
        String out = res.responseBody.toString();
        System.assertEquals(200, res.statusCode, out);
        System.assert(out.contains('Record Created'), out);
        System.assert(out.contains('UOM NOT_A_UOM'), out);
        System.assertEquals(0, uomCount('MAT-U5'));
    }

    @isTest
    static void put_plantsAndUoms_togetherInXsdStructure() {
        String plant = validPlant();
        String uom = validUom();
        // ProductCreate as a single object, nested lists as single objects
        String payload = '{"root":{"ProductCreate":' + product('MAT-X5',
            '"PRODUCT_UOM_DETAILS":' + uomRow(uom, null)
            + ',"PRODUCT_PLANT_DETAILS":{"PLANT":"' + plant + '","Standard_Price":"9.99"}')
            + '}}';
        RestResponse res = put(payload);
        assertCreated(res, 'MAT-X5');
        System.assertEquals(1, plantCount('MAT-X5'));
        System.assertEquals(1, uomCount('MAT-X5'));
    }
}