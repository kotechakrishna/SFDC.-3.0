/*
SAP Product Integration — Product2Int.upsertProduct2 (PUT)

1. UPSERT:
   Creates or updates Product2 records matched by ProductCode.
   The earlier POST/PATCH methods remain commented out.

2. SAP XSD SUPPORT:
   Accepts ProductCreate and ProductUpdate records, with or without
   the root wrapper. Each may be a list, single object, empty string,
   or absent. Legacy flat-list and single-product payloads remain supported.
   Both ProductCreate and ProductUpdate use the same upsert logic.

3. DYNAMIC FIELD MAPPING:
   Product2 fields are mapped through FieldsMapping__c using the SAP XSD
   element name and Salesforce field API name. Values are converted to the
   mapped field's data type, including Checkbox, Number, Currency, Percent,
   and Text. No Product2 field mappings are hardcoded.

4. PARTIAL UPDATES:
   - Missing key: existing Salesforce value remains unchanged.
   - Explicit empty string or null: clears the field; Checkbox becomes false.
   - Key with a value: value is converted and written.
   Applies to Product2, Plant, and UOM fields.

5. PLANT DETAILS:
   Processes PRODUCT_PLANT_DETAILS containing PLANT, Weighted_Avg_Cost,
   Standard_Price, and Currency_Code. Records are upserted into
   Product_Plant_Details__c, matched by Product__c and
   Manufacturing_Plant__c. Existing plant prices can be updated, and
   duplicate plant records are avoided.

6. UOM DETAILS:
   Processes PRODUCT_UOM_DETAILS and upserts records into
   Unit_of_Measure_Details__c, matched by Product__c and Alternative_UOM__c.
   Only fields present in the payload are written.

7. ERROR HANDLING:
   Missing mapping records are errors only when the corresponding key
   carries a value. Invalid Salesforce field mappings and data-type
   conversion failures are reported per product instead of failing the
   entire batch. Plant failures are reported in the response.

8. SORT FIELD:
   The XSD field Sort is represented by SAP_Sort in Product2Wrapper
   because Sort is reserved in Apex. The incoming payload key, mapping
   key, and error messages retain the XSD name Sort, translated during
   payload parsing and wrapper processing.
*/

@RestResource(urlMapping='/product2/*')
global class Product2Int {

    private static final Set<String> NESTED_KEYS = new Set<String>{
        'PRODUCT_PLANT_DETAILS', 'PRODUCT_UOM_DETAILS'
    };

    // XSD element names that cannot be Apex identifiers -> Product2Wrapper
    // property that holds them. FieldsMapping__c and error messages always use
    // the XSD name; only the wrapper property differs.
    private static final Map<String, String> PROPERTY_BY_XSD_KEY = new Map<String, String>{
        'Sort' => 'SAP_Sort'
    };
    private static final Map<String, String> XSD_KEY_BY_PROPERTY = new Map<String, String>{
        'SAP_Sort' => 'Sort'
    };

    // Product2 field tokens keyed by lower-case API name (for type conversion
    // and for validating Salesforce_API_Name__c values from FieldsMapping__c).
    private static Map<String, Schema.SObjectField> productFields {
        get {
            if (productFields == null) {
                productFields = Schema.SObjectType.Product2.fields.getMap();
            }
            return productFields;
        }
        set;
    }

    /*
    One product from the payload together with the keys SAP actually sent.
    Product2Wrapper serializes every property (nulls included), so without these
    sets a key that was not sent could not be told apart from one sent empty.
    plantKeys / uomKeys are index-aligned with wrapper.PRODUCT_PLANT_DETAILS /
    wrapper.PRODUCT_UOM_DETAILS.
    */
    private class ParsedProduct {
        Product2Wrapper wrapper;
        Set<String> keys = new Set<String>();
        List<Set<String>> plantKeys = new List<Set<String>>();
        List<Set<String>> uomKeys = new List<Set<String>>();
    }

    @HttpPut
    global static void upsertProduct2() {
        RestResponse res = RestContext.response;
        try {
            Blob body = RestContext.request.requestBody;
            List<ParsedProduct> requestBodyList = body == null
                ? new List<ParsedProduct>()
                : parseRequestBody(body.toString());

            if (requestBodyList.isEmpty()) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: Request body cannot be empty.');
                return;
            }

            List<ProductResponseWrapper> responseList = new List<ProductResponseWrapper>();

            // One entry per Material (upper-cased key: SOQL matches case-insensitively,
            // Apex map keys do not). Also prevents "Duplicate id in list" on update.
            // ProductCreate rows come before ProductUpdate rows, so for a Material
            // present in both the ProductUpdate row wins.
            Map<String, ParsedProduct> wrapperByCode = new Map<String, ParsedProduct>();
            for (ParsedProduct parsed : requestBodyList) {
                Product2Wrapper requestBody = parsed.wrapper;
                if (String.isBlank(requestBody.Material)) {
                    responseList.add(new ProductResponseWrapper(
                        'error', 'Material is required.', null, null
                    ));
                    continue;
                }
                requestBody.Material = requestBody.Material.trim();
                wrapperByCode.put(requestBody.Material.toUpperCase(), parsed);
            }

            Map<String, Product2> existingByCode = findExistingProducts(wrapperByCode, responseList);
            Map<String, List<String>> productFieldMap = loadProductFieldMap();

            List<Product2> productsToSave = new List<Product2>();
            List<ParsedProduct> savedWrappers = new List<ParsedProduct>();

            for (String code : wrapperByCode.keySet()) {
                ParsedProduct parsed = wrapperByCode.get(code);
                Product2 existingProduct = existingByCode.get(code);
                Product2 product = existingProduct != null
                    ? new Product2(Id = existingProduct.Id)
                    : new Product2();

                String fieldError = applyFields(parsed, product, productFieldMap);
                if (fieldError != null) {
                    responseList.add(new ProductResponseWrapper(
                        'error', fieldError, null, parsed.wrapper.Material
                    ));
                    continue;
                }

                // Keep an existing SKU as it is (legacy SKUs may differ from the Material).
                if (existingProduct != null && String.isNotBlank(existingProduct.Unique_Product_SKU__c)) {
                    product.Unique_Product_SKU__c = existingProduct.Unique_Product_SKU__c;
                }
                productsToSave.add(product);
                savedWrappers.add(parsed);
            }

            if (productsToSave.isEmpty()) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf(JSON.serialize(responseList));
                return;
            }

            // Upsert on Id: records without an Id are inserted, matched ones are updated.
            Database.UpsertResult[] results = Database.upsert(productsToSave, false);

            Map<Id, ParsedProduct> savedByProductId = new Map<Id, ParsedProduct>();
            for (Integer i = 0; i < results.size(); i++) {
                if (results[i].isSuccess()) {
                    savedByProductId.put(results[i].getId(), savedWrappers[i]);
                }
            }

            upsertPlants(savedByProductId, responseList);
            upsertUoms(savedByProductId, responseList);

            for (Integer i = 0; i < results.size(); i++) {
                if (results[i].isSuccess()) {
                    responseList.add(new ProductResponseWrapper(
                        'success',
                        results[i].isCreated() ? 'Record Created' : 'Record Updated',
                        results[i].getId(),
                        savedWrappers[i].wrapper.Material
                    ));
                } else {
                    for (Database.Error err : results[i].getErrors()) {
                        responseList.add(new ProductResponseWrapper(
                            'error',
                            err.getMessage(),
                            null,
                            savedWrappers[i].wrapper.Material
                        ));
                    }
                }
            }

            res.statusCode = 200;
            res.responseBody = Blob.valueOf(JSON.serialize(responseList));

        } catch (DmlException dmlEx) {
            res.statusCode = 400;
            res.responseBody = Blob.valueOf('Error: ' + dmlEx.getMessage());
        } catch (Exception e) {
            res.statusCode = 500;
            res.responseBody = Blob.valueOf('Error: ' + e.getMessage());
        }
    }

    /*
    findExistingProducts
    --------------------
    Returns upper-cased Material -> existing Product2 to update. ProductCode match
    wins; Unique_Product_SKU__c is the fallback. These are reported as errors and
    removed from wrapperByCode so they are neither updated nor created:
    - a ProductCode shared by several products;
    - a ProductCode match with a blank SKU while another product already holds
      that Material as its SKU (filling the SKU would break uniqueness).
    */
    private static Map<String, Product2> findExistingProducts(
        Map<String, ParsedProduct> wrapperByCode,
        List<ProductResponseWrapper> responseList
    ) {
        Map<String, Product2> result = new Map<String, Product2>();
        if (wrapperByCode.isEmpty()) {
            return result;
        }
        Set<String> codes = new Set<String>(wrapperByCode.keySet());

        Map<String, List<Product2>> byProductCode = new Map<String, List<Product2>>();
        Map<String, Product2> bySku = new Map<String, Product2>();

        for (Product2 prod : [
            SELECT Id, ProductCode, Unique_Product_SKU__c
            FROM Product2
            WHERE ProductCode IN :codes OR Unique_Product_SKU__c IN :codes
        ]) {
            if (prod.ProductCode != null && codes.contains(prod.ProductCode.toUpperCase())) {
                String key = prod.ProductCode.toUpperCase();
                if (!byProductCode.containsKey(key)) {
                    byProductCode.put(key, new List<Product2>());
                }
                byProductCode.get(key).add(prod);
            }
            if (prod.Unique_Product_SKU__c != null) {
                bySku.put(prod.Unique_Product_SKU__c.toUpperCase(), prod);
            }
        }

        for (String code : codes) {
            List<Product2> matches = byProductCode.get(code);
            if (matches != null && matches.size() > 1) {
                String material = wrapperByCode.get(code).wrapper.Material;
                responseList.add(new ProductResponseWrapper(
                    'error',
                    'Multiple products found with ProductCode ' + material + '.',
                    null,
                    material
                ));
                wrapperByCode.remove(code);
            } else if (matches != null) {
                Product2 match = matches[0];
                Product2 skuHolder = bySku.get(code);
                if (String.isBlank(match.Unique_Product_SKU__c)
                        && skuHolder != null && skuHolder.Id != match.Id) {
                    String material = wrapperByCode.get(code).wrapper.Material;
                    responseList.add(new ProductResponseWrapper(
                        'error',
                        'ProductCode ' + material + ' matches product ' + match.Id
                            + ', but SKU ' + material + ' already belongs to product '
                            + skuHolder.Id + '. Merge or correct these products.',
                        null,
                        material
                    ));
                    wrapperByCode.remove(code);
                } else {
                    result.put(code, match);
                }
            } else if (bySku.containsKey(code)) {
                result.put(code, bySku.get(code));
            }
        }
        return result;
    }

    // SAP key -> Product2 field API names, from FieldsMapping__c.
    private static Map<String, List<String>> loadProductFieldMap() {
        Map<String, List<String>> productFieldMap = new Map<String, List<String>>();
        for (FieldsMapping__c prodFieldsMapping : [
            SELECT Salesforce_API_Name__c, SAP_Api_Name__c
            FROM FieldsMapping__c
            WHERE Salesforce_Object__c = 'product2'
        ]) {
            if (!productFieldMap.containsKey(prodFieldsMapping.SAP_Api_Name__c)) {
                productFieldMap.put(prodFieldsMapping.SAP_Api_Name__c, new List<String>());
            }
            productFieldMap.get(prodFieldsMapping.SAP_Api_Name__c)
                .add(prodFieldsMapping.Salesforce_API_Name__c);
        }
        return productFieldMap;
    }

    /*
    applyFields
    -----------
    Copies the keys SAP sent onto the product through FieldsMapping__c.
    Keys not in the payload are skipped (the Salesforce value is kept); keys sent
    empty clear the mapped field; keys with a value are converted to the field
    type and written. Returns an error message for the first problem, or null
    when every key was applied.
    */
    private static String applyFields(
        ParsedProduct parsed,
        Product2 product,
        Map<String, List<String>> productFieldMap
    ) {
        Map<String, Object> wrapperMap = (Map<String, Object>) JSON.deserializeUntyped(
            JSON.serialize(parsed.wrapper)
        );
        for (String property : wrapperMap.keySet()) {

            // Nested plant / UOM details are handled separately, not as Product2 fields.
            if (NESTED_KEYS.contains(property)) {
                continue;
            }
            // Wrapper property -> XSD element name (they differ only for "Sort").
            String key = XSD_KEY_BY_PROPERTY.containsKey(property)
                ? XSD_KEY_BY_PROPERTY.get(property)
                : property;
            // Not sent by SAP: leave the Salesforce value as it is.
            if (!parsed.keys.contains(key)) {
                continue;
            }

            Object value = wrapperMap.get(property); // null when sent empty
            List<String> targetFields = productFieldMap.get(key);
            if (targetFields == null || targetFields.isEmpty()) {
                if (value == null) {
                    continue;
                }
                return 'Field ' + key + ' does not exist on Product2.';
            }
            for (String fieldName : targetFields) {
                Schema.SObjectField field = String.isBlank(fieldName)
                    ? null
                    : productFields.get(fieldName.toLowerCase());
                if (field == null) {
                    return 'FieldsMapping__c maps ' + key + ' to ' + fieldName
                        + ', which is not a Product2 field.';
                }
                try {
                    product.put(field, toFieldValue(value, field.getDescribe().getType()));
                } catch (Exception e) {
                    return 'Value "' + String.valueOf(value) + '" for ' + key
                        + ' cannot be stored in ' + fieldName + ': ' + e.getMessage();
                }
            }
        }
        return null;
    }

    // Converts a payload value to what the Salesforce field type accepts.
    private static Object toFieldValue(Object value, Schema.DisplayType fieldType) {
        if (value == null) {
            return null;
        }
        if (fieldType == Schema.DisplayType.BOOLEAN) {
            return toBoolean(value);
        }
        if (fieldType == Schema.DisplayType.DOUBLE
                || fieldType == Schema.DisplayType.CURRENCY
                || fieldType == Schema.DisplayType.PERCENT) {
            return toDecimal(value);
        }
        if (fieldType == Schema.DisplayType.INTEGER) {
            Decimal d = toDecimal(value);
            return d == null ? null : d.intValue();
        }
        if (value instanceof String) {
            return value;
        }
        // A JSON number / boolean going into a text or picklist field.
        return String.valueOf(value);
    }

    // SAP flag convention: 'X' = true. 'true' is accepted as well.
    private static Boolean toBoolean(Object value) {
        if (value == null) {
            return null;
        }
        if (value instanceof Boolean) {
            return (Boolean) value;
        }
        String s = String.valueOf(value).trim();
        return s == 'X' || s.equalsIgnoreCase('true');
    }

    // Accepts JSON numbers and numeric strings; blank -> null; anything else throws.
    private static Decimal toDecimal(Object value) {
        if (value == null) {
            return null;
        }
        if (value instanceof Decimal) {
            return (Decimal) value;
        }
        if (value instanceof Integer) {
            return Decimal.valueOf((Integer) value);
        }
        if (value instanceof Long) {
            return Decimal.valueOf((Long) value);
        }
        if (value instanceof Double) {
            return Decimal.valueOf((Double) value);
        }
        String s = String.valueOf(value).trim();
        return String.isBlank(s) ? null : Decimal.valueOf(s);
    }

    /*
    parseRequestBody
    ----------------
    Accepts, in order of preference:
    - the SAP XSD structure {"root":{"ProductCreate":[..],"ProductUpdate":[..]}}
      (the "root" level is optional); ProductCreate / ProductUpdate may each be a
      list, a single object, "" or absent;
    - the legacy flat list of products, or a single product object.
    SAP/CPI sends an empty element as "" and a single repeating element as an
    object instead of a one-element list, so before deserializing:
    - a blank body becomes an empty list (caller returns 400),
    - null / non-object product items are skipped,
    - "" product values become null (so numeric wrapper properties still parse);
      the key is remembered in ParsedProduct.keys so it still counts as "sent",
    - PRODUCT_PLANT_DETAILS / PRODUCT_UOM_DETAILS are normalised to lists of
      string-valued objects by normalizePlants() / normalizeUoms(), and the keys
      of each row are remembered in plantKeys / uomKeys.
    */
    private static List<ParsedProduct> parseRequestBody(String body) {
        if (String.isBlank(body)) {
            return new List<ParsedProduct>();
        }
        Object parsedBody = JSON.deserializeUntyped(body);
        List<Object> rawList = new List<Object>();
        if (parsedBody instanceof Map<String, Object>) {
            Map<String, Object> top = (Map<String, Object>) parsedBody;
            if (top.get('root') instanceof Map<String, Object>) {
                top = (Map<String, Object>) top.get('root');
            }
            if (top.containsKey('ProductCreate') || top.containsKey('ProductUpdate')) {
                rawList.addAll(toObjectList(top.get('ProductCreate')));
                rawList.addAll(toObjectList(top.get('ProductUpdate')));
            } else {
                rawList.add(top); // legacy: one product object
            }
        } else if (parsedBody instanceof List<Object>) {
            rawList = (List<Object>) parsedBody; // legacy: flat list of products
        }

        List<Object> cleaned = new List<Object>();
        List<ParsedProduct> result = new List<ParsedProduct>();
        for (Object o : rawList) {
            if (!(o instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> rec = (Map<String, Object>) o;
            ParsedProduct parsed = new ParsedProduct();
            for (String key : new List<String>(rec.keySet())) {
                if (NESTED_KEYS.contains(key)) {
                    continue;
                }
                parsed.keys.add(key);
                Object v = rec.get(key);
                if (v instanceof String && String.isBlank((String) v)) {
                    v = null;
                }
                // XSD name -> wrapper property name (differs only for "Sort").
                if (PROPERTY_BY_XSD_KEY.containsKey(key)) {
                    rec.remove(key);
                    rec.put(PROPERTY_BY_XSD_KEY.get(key), v);
                } else {
                    rec.put(key, v);
                }
            }

            List<Object> plants = normalizePlants(rec.get('PRODUCT_PLANT_DETAILS'));
            for (Object p : plants) {
                parsed.plantKeys.add(((Map<String, Object>) p).keySet());
            }
            rec.put('PRODUCT_PLANT_DETAILS', plants);

            List<Object> uoms = normalizeUoms(rec.get('PRODUCT_UOM_DETAILS'));
            for (Object u : uoms) {
                parsed.uomKeys.add(((Map<String, Object>) u).keySet());
            }
            rec.put('PRODUCT_UOM_DETAILS', uoms);

            cleaned.add(rec);
            result.add(parsed);
        }

        List<Product2Wrapper> wrappers = (List<Product2Wrapper>) JSON.deserialize(
            JSON.serialize(cleaned),
            List<Product2Wrapper>.class
        );
        for (Integer i = 0; i < wrappers.size(); i++) {
            result[i].wrapper = wrappers[i];
        }
        return result;
    }

    // A repeating XSD element arrives as a list, as a single object when there is
    // exactly one, or as "" / null when there are none.
    private static List<Object> toObjectList(Object value) {
        if (value instanceof List<Object>) {
            return (List<Object>) value;
        }
        if (value instanceof Map<String, Object>) {
            return new List<Object>{ value };
        }
        return new List<Object>();
    }

    // Every value of a nested row as a trimmed String (numbers converted, blanks
    // and nested structures -> null) so the String-typed detail classes always
    // deserialize. The key set of the result is the key set of the source.
    private static Map<String, Object> stringValues(Map<String, Object> source) {
        Map<String, Object> result = new Map<String, Object>();
        for (String key : source.keySet()) {
            Object v = source.get(key);
            if (v == null || v instanceof List<Object> || v instanceof Map<String, Object>) {
                result.put(key, null);
                continue;
            }
            String s = String.valueOf(v).trim();
            result.put(key, String.isBlank(s) ? null : s);
        }
        return result;
    }

    /*
    normalizePlants
    ---------------
    Missing / null / "" / any other non-list value -> [].
    A single plant object -> one-element list.
    Inside a list, null / "" / non-object items and rows with a blank PLANT are
    dropped; a numeric PLANT (e.g. 2140) is converted to a string. The other
    plant values (Weighted_Avg_Cost, Standard_Price, Currency_Code) are kept.
    */
    private static List<Object> normalizePlants(Object plants) {
        List<Object> result = new List<Object>();
        for (Object p : toObjectList(plants)) {
            if (!(p instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> plant = stringValues((Map<String, Object>) p);
            if (plant.get('PLANT') == null) {
                continue;
            }
            result.add(plant);
        }
        return result;
    }

    // Same shape handling as normalizePlants. Rows with no values at all are
    // dropped; a row without Alternative_UOM is kept so upsertUoms can report it.
    private static List<Object> normalizeUoms(Object uoms) {
        List<Object> result = new List<Object>();
        for (Object u : toObjectList(uoms)) {
            if (!(u instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> uom = stringValues((Map<String, Object>) u);
            Boolean hasValue = false;
            for (Object v : uom.values()) {
                if (v != null) {
                    hasValue = true;
                    break;
                }
            }
            if (hasValue) {
                result.add(uom);
            }
        }
        return result;
    }

    private static String childKey(Id productId, String code) {
        return String.valueOf(productId) + '|' + code;
    }

    /*
    upsertPlants
    ------------
    Writes PRODUCT_PLANT_DETAILS to Product_Plant_Details__c for a batch of
    products (one query, one DML).
    - Existing rows are matched on Product__c + Manufacturing_Plant__c and
      updated; everything else is inserted. Re-sending the same material never
      duplicates a plant record.
    - Plant codes repeated within one payload are processed once.
    - Weighted_Avg_Cost__c, Standard_Price__c and Currency_Code__c are written
      only when the payload row contains that key; a key sent empty clears the
      field, a missing key leaves it unchanged.
    - Each failed row (for example a plant code that is not a valid picklist
      value, or a price that is not a number) is added to responseList as an
      'error' entry instead of being silently dropped.

    Parameters:
    - savedByProductId: each successfully saved Product2 Id -> its parsed
      payload (plant rows plus the keys present in each row).
    - responseList: the response list the caller is building.
    */
    private static void upsertPlants(
        Map<Id, ParsedProduct> savedByProductId,
        List<ProductResponseWrapper> responseList
    ) {
        if (savedByProductId.isEmpty()) {
            return;
        }

        Map<String, Product_Plant_Details__c> existingByKey =
            new Map<String, Product_Plant_Details__c>();
        for (Product_Plant_Details__c existing : [
            SELECT Id, Product__c, Manufacturing_Plant__c
            FROM Product_Plant_Details__c
            WHERE Product__c IN :savedByProductId.keySet()
        ]) {
            existingByKey.put(
                childKey(existing.Product__c, existing.Manufacturing_Plant__c), existing
            );
        }

        List<Product_Plant_Details__c> toSave = new List<Product_Plant_Details__c>();
        List<String> labels = new List<String>();      // plant code per toSave row
        List<String> materials = new List<String>();   // Material per toSave row
        Set<String> seen = new Set<String>();

        for (Id productId : savedByProductId.keySet()) {
            ParsedProduct parsed = savedByProductId.get(productId);
            List<Product2Wrapper.PlantDetail> plants = parsed.wrapper.PRODUCT_PLANT_DETAILS;
            if (plants == null) {
                continue;
            }
            for (Integer i = 0; i < plants.size(); i++) {
                Product2Wrapper.PlantDetail pd = plants[i];
                Set<String> sent = parsed.plantKeys[i];
                if (pd == null || String.isBlank(pd.PLANT)) {
                    continue;
                }
                String plantCode = pd.PLANT.trim();
                String key = childKey(productId, plantCode);
                if (seen.contains(key)) {
                    continue; // repeated within this payload
                }
                seen.add(key);

                Product_Plant_Details__c existing = existingByKey.get(key);
                Product_Plant_Details__c row = existing != null
                    ? new Product_Plant_Details__c(Id = existing.Id)
                    : new Product_Plant_Details__c(
                        Product__c = productId,
                        Manufacturing_Plant__c = plantCode
                    );

                Boolean hasUpdate = false;
                try {
                    if (sent.contains('Weighted_Avg_Cost')) {
                        row.Weighted_Avg_Cost__c = toDecimal(pd.Weighted_Avg_Cost);
                        hasUpdate = true;
                    }
                    if (sent.contains('Standard_Price')) {
                        row.Standard_Price__c = toDecimal(pd.Standard_Price);
                        hasUpdate = true;
                    }
                    if (sent.contains('Currency_Code')) {
                        row.Currency_Code__c = pd.Currency_Code;
                        hasUpdate = true;
                    }
                } catch (Exception e) {
                    responseList.add(new ProductResponseWrapper(
                        'error',
                        'Plant ' + plantCode + ': ' + e.getMessage(),
                        null,
                        parsed.wrapper.Material
                    ));
                    continue;
                }

                if (existing != null && !hasUpdate) {
                    continue; // already there and nothing new to write
                }
                toSave.add(row);
                labels.add(plantCode);
                materials.add(parsed.wrapper.Material);
            }
        }

        if (toSave.isEmpty()) {
            return;
        }

        // allOrNone = false so one bad plant row doesn't block the others.
        Database.UpsertResult[] plantResults = Database.upsert(toSave, false);

        for (Integer i = 0; i < plantResults.size(); i++) {
            if (!plantResults[i].isSuccess()) {
                for (Database.Error err : plantResults[i].getErrors()) {
                    responseList.add(new ProductResponseWrapper(
                        'error',
                        'Plant ' + labels[i] + ': ' + err.getMessage(),
                        null,
                        materials[i]
                    ));
                }
            }
        }
    }

    /*
    upsertUoms
    ----------
    Writes PRODUCT_UOM_DETAILS to Unit_of_Measure_Details__c for a batch of
    products (one query, one DML), matched on Product__c + Alternative_UOM__c.
    - A row without Alternative_UOM cannot be matched and is reported as an error.
    - Rows repeated within one payload are processed once.
    - Only keys present in the payload row are written: a key sent empty clears
      the field, a missing key leaves it unchanged. Numeric fields are parsed
      from the XSD strings; Leading_Batch_UOM / Valuated_Batch_UOM use the SAP
      'X' flag convention.
    - Name (required text) is set on insert only, as "<Material> - <Alternative_UOM>".
    - The *_ISO elements have no field on Unit_of_Measure_Details__c and are not stored.
    - Failed rows are reported in responseList as 'error' entries.
    */
    private static void upsertUoms(
        Map<Id, ParsedProduct> savedByProductId,
        List<ProductResponseWrapper> responseList
    ) {
        if (savedByProductId.isEmpty()) {
            return;
        }

        Map<String, Unit_of_Measure_Details__c> existingByKey =
            new Map<String, Unit_of_Measure_Details__c>();
        for (Unit_of_Measure_Details__c existing : [
            SELECT Id, Product__c, Alternative_UOM__c
            FROM Unit_of_Measure_Details__c
            WHERE Product__c IN :savedByProductId.keySet()
        ]) {
            if (existing.Alternative_UOM__c != null) {
                existingByKey.put(
                    childKey(existing.Product__c, existing.Alternative_UOM__c.toUpperCase()),
                    existing
                );
            }
        }

        List<Unit_of_Measure_Details__c> toSave = new List<Unit_of_Measure_Details__c>();
        List<String> labels = new List<String>();
        List<String> materials = new List<String>();
        Set<String> seen = new Set<String>();

        for (Id productId : savedByProductId.keySet()) {
            ParsedProduct parsed = savedByProductId.get(productId);
            List<Product2Wrapper.UomDetail> uoms = parsed.wrapper.PRODUCT_UOM_DETAILS;
            if (uoms == null) {
                continue;
            }
            String material = parsed.wrapper.Material;
            for (Integer i = 0; i < uoms.size(); i++) {
                Product2Wrapper.UomDetail ud = uoms[i];
                Set<String> sent = parsed.uomKeys[i];
                if (ud == null) {
                    continue;
                }
                if (String.isBlank(ud.Alternative_UOM)) {
                    responseList.add(new ProductResponseWrapper(
                        'error',
                        'UOM detail skipped: Alternative_UOM is required.',
                        null,
                        material
                    ));
                    continue;
                }
                String uom = ud.Alternative_UOM.trim();
                String key = childKey(productId, uom.toUpperCase());
                if (seen.contains(key)) {
                    continue;
                }
                seen.add(key);

                Unit_of_Measure_Details__c existing = existingByKey.get(key);
                Unit_of_Measure_Details__c row = existing != null
                    ? new Unit_of_Measure_Details__c(Id = existing.Id)
                    : new Unit_of_Measure_Details__c(
                        Product__c = productId,
                        Alternative_UOM__c = uom,
                        Name = uomName(material, uom)
                    );

                try {
                    applyUomFields(ud, sent, row);
                } catch (Exception e) {
                    responseList.add(new ProductResponseWrapper(
                        'error',
                        'UOM ' + uom + ': ' + e.getMessage(),
                        null,
                        material
                    ));
                    continue;
                }
                toSave.add(row);
                labels.add(uom);
                materials.add(material);
            }
        }

        if (toSave.isEmpty()) {
            return;
        }

        Database.UpsertResult[] uomResults = Database.upsert(toSave, false);

        for (Integer i = 0; i < uomResults.size(); i++) {
            if (!uomResults[i].isSuccess()) {
                for (Database.Error err : uomResults[i].getErrors()) {
                    responseList.add(new ProductResponseWrapper(
                        'error',
                        'UOM ' + labels[i] + ': ' + err.getMessage(),
                        null,
                        materials[i]
                    ));
                }
            }
        }
    }

    // Name is a required text field (80 chars) on Unit_of_Measure_Details__c.
    private static String uomName(String material, String uom) {
        String name = (String.isBlank(material) ? '' : material + ' - ') + uom;
        return name.length() > 80 ? name.substring(0, 80) : name;
    }

    // XSD PRODUCT_UOM_DETAILS element -> Unit_of_Measure_Details__c field.
    // Only keys present in the payload row (sent) are written.
    private static void applyUomFields(
        Product2Wrapper.UomDetail ud,
        Set<String> sent,
        Unit_of_Measure_Details__c row
    ) {
        if (sent.contains('Numerator')) {
            row.Numerator__c = toDecimal(ud.Numerator);
        }
        if (sent.contains('Denominator')) {
            row.Denominator__c = toDecimal(ud.Denominator);
        }
        if (sent.contains('EAN_UPC')) {
            row.EAN_UPC__c = ud.EAN_UPC;
        }
        if (sent.contains('EAN_Category')) {
            row.EAN_Category__c = ud.EAN_Category;
        }
        if (sent.contains('Length')) {
            row.Length__c = toDecimal(ud.Length);
        }
        if (sent.contains('Width')) {
            row.Width__c = toDecimal(ud.Width);
        }
        if (sent.contains('Height')) {
            row.Height__c = toDecimal(ud.Height);
        }
        if (sent.contains('Dimension_Unit')) {
            row.Dimension_Unit__c = ud.Dimension_Unit;
        }
        if (sent.contains('Volume')) {
            row.Volume__c = toDecimal(ud.Volume);
        }
        if (sent.contains('Volume_Unit')) {
            row.Volume_Unit__c = ud.Volume_Unit;
        }
        if (sent.contains('Gross_Weight')) {
            row.Gross_Weight__c = toDecimal(ud.Gross_Weight);
        }
        if (sent.contains('Weight_Unit')) {
            row.Unit_of_Weight__c = ud.Weight_Unit;
        }
        if (sent.contains('Lower_Level_UOM')) {
            row.Lower_Level_UOM__c = ud.Lower_Level_UOM;
        }
        if (sent.contains('Internal_Characteristic')) {
            row.Internal_Characteristic__c = toDecimal(ud.Internal_Characteristic);
        }
        if (sent.contains('UOM_Sort_Number')) {
            row.UOM_Sort_Number__c = toDecimal(ud.UOM_Sort_Number);
        }
        if (sent.contains('Leading_Batch_UOM')) {
            row.Leading_Batch_UOM__c = toBoolean(ud.Leading_Batch_UOM) == true;
        }
        if (sent.contains('Valuated_Batch_UOM')) {
            row.Valuated_Batch_UOM__c = toBoolean(ud.Valuated_Batch_UOM) == true;
        }
        if (sent.contains('Characteristic_Unit')) {
            row.Characteristic_Unit__c = ud.Characteristic_Unit;
        }
        if (sent.contains('GTIN_Variant')) {
            row.GTIN_Variant__c = ud.GTIN_Variant;
        }
        if (sent.contains('Net_Weight')) {
            row.Net_Weight__c = toDecimal(ud.Net_Weight);
        }
        if (sent.contains('No_of_Lower_Level_Units')) {
            row.No_of_Lower_Level_Units__c = toDecimal(ud.No_of_Lower_Level_Units);
        }
        if (sent.contains('EWM_CW_UOM_Category')) {
            row.EWM_CW_UOM_Category__c = ud.EWM_CW_UOM_Category;
        }
    }

   /** @HttpPost
    global static void createProduct2() {
        try {
            // Parse the request body
            RestRequest req = RestContext.request;
            RestResponse res = RestContext.response;
            
            // Deserialize the request body into a list
            List<Product2Wrapper> requestBodyList = parseRequestBody(req.requestBody.toString());

            //strt changes
            List<Map<String, Object>> wrapperMap1 = new List<Map<String, Object>>();
            List<String> productCodeList = new List<String>();
            
            for(Product2Wrapper requestBody : requestBodyList){
                Map<String, Object> wrapperMap = (Map<String, Object>) JSON.deserializeUntyped(
                    JSON.serialize(requestBody)
                );
                wrapperMap1.add(wrapperMap);
            }
            
            for(Map<String, Object> wrapper : wrapperMap1){
                productCodeList.add((String) wrapper.get('Material'));
            }
            
            // Validate the input
            if (requestBodyList == null || requestBodyList.isEmpty()) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: Request body cannot be empty.');
                return;
            }
            
            // Create a new Product2 List
            List<Product2> newProductList = new List<Product2>();

            // PRODUCT PLANT: Stores each product's plant list for later child-record creation.
            List<List<Product2Wrapper.PlantDetail>> plantDetailsPerProduct =
                new List<List<Product2Wrapper.PlantDetail>>();

            List<ProductResponseWrapper> responseList = new List<ProductResponseWrapper>();
            
            map<String,List<String>> productFieldMap = new map<String,List<String>>();
            
            for (FieldsMapping__c prodFieldsMapping : [
                SELECT Id, Salesforce_API_Name__c, SAP_Api_Name__c, Salesforce_Object__c
                FROM FieldsMapping__c
                WHERE Salesforce_Object__c IN ('product2','Product_Plant_Details__c')
            ]){
                if(productFieldMap.containsKey(prodFieldsMapping.SAP_Api_Name__c)){
                    productFieldMap.get(prodFieldsMapping.SAP_Api_Name__c)
                        .add(prodFieldsMapping.Salesforce_API_Name__c);
                }else{
                    productFieldMap.put(
                        prodFieldsMapping.SAP_Api_Name__c,
                        new List<String>{prodFieldsMapping.Salesforce_API_Name__c}
                    );
                }
            }
            
            for(Product2Wrapper requestBody : requestBodyList){
                Product2 newProduct = new Product2();
                Boolean validProduct = true;
                
                Map<String, Object> wrapperMap = (Map<String, Object>) JSON.deserializeUntyped(
                    JSON.serialize(requestBody)
                );
                
                // Set the fields dynamically
                for (String key : wrapperMap.keySet()) {

                    // PRODUCT PLANT: Nested plant details are handled separately, not as Product2 fields.
                    if (key == 'PRODUCT_PLANT_DETAILS') {
                        continue;
                    }
                    
                    if (productFieldMap.containsKey(key) && productFieldMap.get(key).size() > 0) {
                        for(string s : productFieldMap.get(key)){
                            if(s == 'isActive' && wrapperMap.get(key) == 'X'){
                                newProduct.put(s, true);
                            }else if(s == 'isActive' && wrapperMap.get(key) != 'X'){
                                newProduct.put(s, false);
                            }else{
                                newProduct.put(s, wrapperMap.get(key));
                            }
                        }
                    } else {
                        ProductResponseWrapper prodRes = new ProductResponseWrapper(
                            'error',
                            'Field ' + key + ' does not exist on Product2.',
                            null,
                            (String) wrapperMap.get('Material')
                        );
                        responseList.add(prodRes);
                        validProduct = false;
                        break;
                    }
                }
                
                if(validProduct){
                    newProductList.add(newProduct);

                    // PRODUCT PLANT: Keeps this product's plant list aligned with the Product2 index.
                    plantDetailsPerProduct.add(requestBody.PRODUCT_PLANT_DETAILS);
                }
            }
            
            // OPTIMIZATION 3: if nothing was valid, still send back a real error
            // response instead of an empty one, so CPI can see what went wrong.
            if(newProductList.size() == 0){
                res.statusCode = 400;
                res.responseBody = Blob.valueOf(JSON.serialize(responseList));
                return;
            }
            
            Database.SaveResult[] srList = Database.insert(newProductList, false);

            // PRODUCT PLANT: Build a map of successfully created Product2 Id -> its plant list,
            // and a map of Product2 Id -> ProductCode (needed for error messages later).
            Map<Id, List<Product2Wrapper.PlantDetail>> plantsByProductId =
                new Map<Id, List<Product2Wrapper.PlantDetail>>();
            Map<Id, String> productCodeById = new Map<Id, String>();

            for (Integer i = 0; i < srList.size(); i++) {
                if (srList[i].isSuccess()) {
                    plantsByProductId.put(srList[i].getId(), plantDetailsPerProduct[i]);
                    productCodeById.put(srList[i].getId(), newProductList[i].ProductCode);
                }
            }

            // PRODUCT PLANT: Creates plant child records for every successfully created product,
            // skipping duplicates and reporting any failures (see method below).
            createMissingPlants(plantsByProductId, productCodeById, responseList);
            
            for (Integer i = 0; i < srList.size(); i++) {
                if (srList[i].isSuccess()) {
                    ProductResponseWrapper prodRes = new ProductResponseWrapper(
                        'success',
                        'Record Created',
                        srList[i].getId(),
                        newProductList[i].ProductCode
                    );
                    responseList.add(prodRes);
                } else {
                    for (Database.Error err : srList[i].getErrors()) {
                        ProductResponseWrapper prodRes = new ProductResponseWrapper(
                            'error',
                            err.getMessage(),
                            null,
                            newProductList[i].ProductCode
                        );
                        responseList.add(prodRes);
                    }
                }
            }
            
            // Set the response with the new Product2 ID
            res.statusCode = 201;
            res.responseBody = Blob.valueOf(JSON.serialize(responseList));
            System.debug('responseList: ' + Blob.valueOf(JSON.serialize(responseList)));
            
        } catch (DmlException dmlEx) {
            RestContext.response.statusCode = 400;
            RestContext.response.responseBody = Blob.valueOf(
                'Error: ' + dmlEx.getMessage()
            );
        } catch (Exception e) {
            RestContext.response.statusCode = 500;
            RestContext.response.responseBody = Blob.valueOf(
                'Error: ' + e.getMessage()
            );
        }
    }
    
    
    @HttpPatch
    global static void updateProduct2() {
        try {
            // Parse the request body
            RestRequest req = RestContext.request;
            RestResponse res = RestContext.response;
            
            // Deserialize the request body into a list
            List<Product2Wrapper> requestBodyList = parseRequestBody(req.requestBody.toString());

            // Validate the input
            if (requestBodyList == null || requestBodyList.isEmpty()) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: Request body cannot be empty.');
                return;
            }

            // Extract the unique ProductCodes from the request
            List<String> productCodeList = new List<String>();
            
            for (Product2Wrapper requestBody : requestBodyList) {
                Map<String, Object> wrapperMap = (Map<String, Object>) JSON.deserializeUntyped(
                    JSON.serialize(requestBody)
                );
                
                if (wrapperMap.containsKey('Material')) {
                    productCodeList.add((String) wrapperMap.get('Material'));
                }
            }
            
            // Query existing Product2 records based on ProductCode
            Map<String, Product2> existingProductsMap = new Map<String, Product2>();
            
            for (Product2 prod : [
                SELECT Id, ProductCode, Unique_Product_SKU__c
                FROM Product2
                WHERE Unique_Product_SKU__c IN :productCodeList
            ]) {
                existingProductsMap.put(
                    prod.Unique_Product_SKU__c,
                    prod
                );
            }
            
            // Map for field mapping
            // NOTE: this only loads mappings for 'product2' - plant fields are
            // handled separately by createMissingPlants(), not through this map.
            Map<String, List<String>> productFieldMap =
                new Map<String, List<String>>();
            
            for (FieldsMapping__c prodFieldsMapping : [
                SELECT Salesforce_API_Name__c, SAP_Api_Name__c, Salesforce_Object__c
                FROM FieldsMapping__c
                WHERE Salesforce_Object__c = 'product2'
            ]) {
                if(productFieldMap.containsKey(prodFieldsMapping.SAP_Api_Name__c)){
                    productFieldMap.get(prodFieldsMapping.SAP_Api_Name__c)
                        .add(prodFieldsMapping.Salesforce_API_Name__c);
                }else{
                    productFieldMap.put(
                        prodFieldsMapping.SAP_Api_Name__c,
                        new List<String>{prodFieldsMapping.Salesforce_API_Name__c}
                    );
                }
            }
            
            // Prepare lists for updates and responses
            List<Product2> productsToUpdate = new List<Product2>();

            // PRODUCT PLANT: Stores each product's plant list for later child-record creation.
            List<List<Product2Wrapper.PlantDetail>> plantDetailsPerProduct =
                new List<List<Product2Wrapper.PlantDetail>>();

            List<ProductResponseWrapper> responseList =
                new List<ProductResponseWrapper>();
            
            // Process each incoming record
            for (Product2Wrapper requestBody : requestBodyList) {
                Map<String, Object> wrapperMap = (Map<String, Object>) JSON.deserializeUntyped(
                    JSON.serialize(requestBody)
                );
                
                String productCode = (String) wrapperMap.get('Material');
                
                if (existingProductsMap.containsKey(productCode)) {
                    Product2 existingProduct =
                        existingProductsMap.get(productCode);
                    
                    Boolean validProduct = true;
                    Object myColor = wrapperMap.remove('Material');
                    
                    // Update fields dynamically
                    for (String key : wrapperMap.keySet()) {

                        // PRODUCT PLANT: Nested plant details are handled separately, not as Product2 fields.
                        if (key == 'PRODUCT_PLANT_DETAILS') {
                            continue;
                        }
                        
                        if (
                            productFieldMap.containsKey(key) &&
                            productFieldMap.get(key).size() > 0
                        ) {
                            for(String s : productFieldMap.get(key)){
                                if(s == 'isActive' && wrapperMap.get(key) == 'X'){
                                    existingProduct.put(s, true);
                                }else if(
                                    s == 'isActive' &&
                                    wrapperMap.get(key) != 'X'
                                ){
                                    existingProduct.put(s, false);
                                }else{
                                    existingProduct.put(
                                        s,
                                        wrapperMap.get(key)
                                    );
                                }
                            }
                        } else {
                            ProductResponseWrapper prodRes =
                                new ProductResponseWrapper(
                                    'error',
                                    'Field ' + key +
                                    ' does not exist on Product2.',
                                    null,
                                    productCode
                                );
                            
                            responseList.add(prodRes);
                            validProduct = false;
                            break;
                        }
                    }
                    
                    if (validProduct) {
                        productsToUpdate.add(existingProduct);

                        // PRODUCT PLANT: Keeps this product's plant list aligned with the update list.
                        plantDetailsPerProduct.add(
                            requestBody.PRODUCT_PLANT_DETAILS
                        );
                    }
                } else {
                    ProductResponseWrapper prodRes =
                        new ProductResponseWrapper(
                            'error',
                            'Product with ProductCode ' +
                            productCode +
                            ' does not exist.',
                            null,
                            productCode
                        );
                    
                    responseList.add(prodRes);
                }
            }
            
            // Perform the update
            Database.SaveResult[] srList =
                Database.update(productsToUpdate, false);

            // PRODUCT PLANT: Build a map of successfully updated Product2 Id -> its plant list,
            // and a map of Product2 Id -> ProductCode (needed for error messages later).
            Map<Id, List<Product2Wrapper.PlantDetail>> plantsByProductId =
                new Map<Id, List<Product2Wrapper.PlantDetail>>();
            Map<Id, String> productCodeById = new Map<Id, String>();

            for (Integer i = 0; i < srList.size(); i++) {
                if (srList[i].isSuccess()) {
                    plantsByProductId.put(productsToUpdate[i].Id, plantDetailsPerProduct[i]);
                    productCodeById.put(productsToUpdate[i].Id, productsToUpdate[i].ProductCode);
                }
            }

            // PRODUCT PLANT: Creates plant child records for every successfully updated product,
            // skipping ones that already exist and reporting any failures (see method below).
            createMissingPlants(plantsByProductId, productCodeById, responseList);
            
            for (Integer i = 0; i < srList.size(); i++) {
                if (srList[i].isSuccess()) {
                    ProductResponseWrapper prodRes =
                        new ProductResponseWrapper(
                            'success',
                            'Record Updated',
                            srList[i].getId(),
                            productsToUpdate[i].ProductCode
                        );
                    responseList.add(prodRes);
                } else {
                    for (Database.Error err : srList[i].getErrors()) {
                        ProductResponseWrapper prodRes =
                            new ProductResponseWrapper(
                                'error',
                                err.getMessage(),
                                null,
                                productsToUpdate[i].ProductCode
                            );
                        responseList.add(prodRes);
                    }
                }
            }
            
            // Set the response
            res.statusCode = 200;
            res.responseBody = Blob.valueOf(JSON.serialize(responseList));
            
            System.debug('responseList: ' + res.responseBody);
            System.debug('responseList: ' + JSON.serialize(responseList));

        } catch (DmlException dmlEx) {
            RestContext.response.statusCode = 400;
            RestContext.response.responseBody = Blob.valueOf(
                'Error: ' + dmlEx.getMessage()
            );
        } catch (Exception e) {
            RestContext.response.statusCode = 500;
            RestContext.response.responseBody = Blob.valueOf(
                'Error: ' + e.getMessage()
            );
        }
    }

    /*
    upsertProduct2 (PUT)
    --------------------
    Creates or updates products in one call, matched on ProductCode (= SAP Material):
    1. A product whose ProductCode matches is updated.
    2. If no ProductCode matches, a product with the same Unique_Product_SKU__c is
       updated instead (legacy records), since inserting would fail on the unique SKU.
    3. Otherwise a new product is created.
    Several products sharing one ProductCode is reported as an error rather than
    guessing which one to update. If the same Material appears more than once in
    a payload, the last occurrence wins.
    Unique_Product_SKU__c: set on new products; on existing products it is only
    filled in when blank and is never changed once it has a value.
    ****/


}