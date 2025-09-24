using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace Restaurant.Models
{
    [Table("menu_categories", Schema = "restaurant")]
    public class MenuCategory
    {
        [Key]
        [Column("category_id")]
        public int CategoryId { get; set; }

        [Column("name")]
        [Required]
        public string Name { get; set; } = string.Empty;

        [Column("parent_id")]
        public int? ParentId { get; set; }

        // Navigation property: 1 category có nhiều món
        public ICollection<MenuItem>? MenuItems { get; set; }
    }
}
