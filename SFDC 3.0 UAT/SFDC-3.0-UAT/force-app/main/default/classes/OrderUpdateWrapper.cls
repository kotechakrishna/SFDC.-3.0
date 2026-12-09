public class OrderUpdateWrapper {
 public Order Order { get; set; }
	public class Order {
		public String OPP_CODE { get; set; }	//PGP-0001078-2025
		public String OPP_NAME{ get; set; }	//Test
        public String CONTRACT{ get; set; }
		public String SALES_ORDER{ get; set; }	//0010005047
		public String PO_NUMBER{ get; set; }	//12345678
		public String PO_DATE{ get; set; }	//
		public String ORDER_STATUS{ get; set; }//C
		public String ORDER_TYPE{ get; set; }	//ZDOM
		public String OPP_RECORDID{ get; set; }	//006H3000002zcTJIAY
		public String OPP_RECORDTYPE{ get; set; }	//
		public String ORDER_ID{ get; set; }	//a0BH3000000Iv6mMAC
		public String DISTR_CHANNEL{ get; set; }
		public String DIVISION{ get; set; }
		public List<ORDER_ITEMS> ORDER_ITEMS{ get; set; }
	}
	public class ORDER_ITEMS {
		public Decimal ORDER_ITEM{ get; set; }	//10
        public String OLI_ID{ get; set; }
		public String MATERIAL_DES{ get; set; }	//100 ML Cola-EB65-TEST
		public String ITEM_STATUS{ get; set; }	//A
		public Decimal ITEM_QTY{ get; set; }	//20
		public String UOM{ get; set; }	//EA
        public String SALES_ORDER{ get; set; }
        public String SALES_ORDER_OLD{ get; set; }
		public Decimal ITEM_QTY_BAL{ get; set; }	//0
		public String OPP_CODE{ get; set; }	//PGP-0001078-2025
		public String OPP_RECORDID{ get; set; }//006H3000002zcTJIAY
		public String ORDER_ID{ get; set; }//a0BH3000000Iv6mMAC
		public String SALES_ORDER_ID{ get; set; }	//
		public String CUSTOMER_CODE{ get; set; }	//
		public String PLANT{ get; set; }
		public List<DEL_ITEMS> DEL_ITEMS{ get; set; }
	}
	public class DEL_ITEMS {
	}
}