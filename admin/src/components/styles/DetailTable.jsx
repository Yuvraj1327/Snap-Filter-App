// A two-column read-only table (label, value) used by the style dialogs.
export default function DetailTable({ rows }) {
  return (
    <table className="table" style={{ width: '100%' }}>
      <tbody>
        {rows.map(([label, value]) => (
          <tr key={label}>
            <th scope="row" style={{ textAlign: 'left', fontWeight: 500 }}>{label}</th>
            <td>{value}</td>
          </tr>
        ))}
      </tbody>
    </table>
  )
}
