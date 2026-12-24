import {
    FiBookOpen,
    FiFileText,
    FiList,
    FiFlag,
    FiLayers,
    FiCompass,
    FiTerminal,
    FiPlay,
    FiCheck,
    FiRefreshCw,
    FiSave,
    FiGrid,
    FiDownload,
} from "react-icons/fi";

const icons = {
    book: FiBookOpen,
    scroll: FiFileText,
    list: FiList,
    flag: FiFlag,
    layers: FiLayers,
    compass: FiCompass,
    terminal: FiTerminal,
    play: FiPlay,
    check: FiCheck,
    reset: FiRefreshCw,
    save: FiSave,
    table: FiGrid,
    download: FiDownload,
};
export function Icon({ name }: { name: keyof typeof icons }) {
    const Symbol = icons[name];
    return <Symbol className="icon" aria-hidden="true" />;
}
