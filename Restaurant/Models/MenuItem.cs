using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace Restaurant.Models
{
    [Table("menu_items", Schema = "restaurant")]
    public class MenuItem
    {
        [Key]
        [Column("item_id")]
        public int ItemId { get; set; }

        [Column("category_id")]
        [ForeignKey(nameof(Category))]
        public int CategoryId { get; set; }

        // Navigation property: Món ăn thuộc 1 category
        public MenuCategory? Category { get; set; }

        [Column("name")]
        [Required]
        public string Name { get; set; } = string.Empty;

        [Column("sku")]
        public string? Sku { get; set; }

        [Column("description")]
        public string? Description { get; set; }

        [Column("price")]
        [Range(0, double.MaxValue)]
        public decimal Price { get; set; }

        [Column("tax_id")]
        [ForeignKey(nameof(Tax))]
        public int TaxId { get; set; }

        // Navigation property: Món ăn có 1 Tax
        public Tax? Tax { get; set; }

        [Column("is_active")]
        public bool IsActive { get; set; }

        [Column("kitchen_station")]
        public string? KitchenStation { get; set; }

        [Column("prep_time_min")]
        public int PrepTimeMin { get; set; }

        [Column("can_discount")]
        public bool CanDiscount { get; set; }
    }
}
